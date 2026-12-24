# frozen_string_literal: true

require "minitest/autorun"
require "fileutils"
require "json"
require "open3"
require "tmpdir"
require "yaml"

ROOT = File.expand_path("..", __dir__)
BIN = File.join(ROOT, "bin/solarbeam")
load BIN

class SolarbeamTest < Minitest::Test
  GH = <<~'SH'
    #!/bin/sh
    case "$1 $2" in
      "repo view") echo '{"nameWithOwner":"Acme/MyApp","defaultBranchRef":{"name":"main"}}' ;;
      "secret list") ls "$FAKE/secrets" ;;
      "secret set") cat > "$FAKE/secrets/$3" ;;
      "run list") ;;
    esac
  SH
  SSH = <<~'SH'
    #!/bin/sh
    for last; do :; done
    [ -z "$SSH_FAILS" ] || { echo "Permission denied" >&2; exit 255; }
    [ "$last" = true ] || HOME="$FAKE/server" sh -c "$last"
  SH
  CI = <<~YAML
    name: CI
    on:
      pull_request:
      push:
        branches: [ main ]
    concurrency:
      group: ci
      cancel-in-progress: true
    jobs:
      # Checks
      lint:
        runs-on: ubuntu-latest
      test:
        runs-on: ubuntu-latest
  YAML

  def setup
    @root = Dir.mktmpdir
    @repo = File.join(@root, "repo")
    @fake = File.join(@root, "fake")
    FileUtils.mkdir_p([@repo, "#{@fake}/bin", "#{@fake}/secrets", "#{@fake}/server/.ssh"])
    { "gh" => GH, "ssh" => SSH }.each do |name, script|
      File.write("#{@fake}/bin/#{name}", script)
      File.chmod(0o755, "#{@fake}/bin/#{name}")
    end
    system("git", "init", "-q", @repo)
    put "Dockerfile", "FROM scratch\nEXPOSE 8000\n"
    put ".env.deploy", "APP_KEY=\"base64:a=b\"\nMAIL_KEY=re_123 # mail\n"
  end

  def teardown
    FileUtils.rm_rf(@root)
  end

  def put(path, text)
    FileUtils.mkdir_p(File.dirname("#{@repo}/#{path}"))
    File.write("#{@repo}/#{path}", text)
  end

  def read(path)
    File.read("#{@repo}/#{path}")
  end

  def secret(name)
    File.read("#{@fake}/secrets/#{name}")
  end

  def authorized_keys
    "#{@fake}/server/.ssh/authorized_keys"
  end

  def solarbeam(*args, env: {})
    env = { "PATH" => "#{@fake}/bin:#{ENV.fetch('PATH')}", "FAKE" => @fake, "SOLARBEAM_DOMAIN" => nil }.merge(env)
    out, status = Open3.capture2e(env, RbConfig.ruby, BIN, *args, chdir: @repo)
    [out, status.success?]
  end

  def init(**options)
    solarbeam("init", "--domain", "myapp.invalid", **options)
  end

  def test_init_writes_a_deployable_setup
    out, = init

    raw = read("config/deploy.yml")
    prev = ENV["GITHUB_ACTIONS"]
    ENV.delete("GITHUB_ACTIONS")
    config = YAML.safe_load(ERB.new(raw, trim_mode: "-").result)
    assert_equal ["myapp", "acme/myapp/app", ["bulbasaur"]], config.values_at("service", "image", "servers")
    assert_equal ["myapp.invalid", 8000], config["proxy"].values_at("host", "app_port")
    assert_equal %w[APP_KEY MAIL_KEY], config["env"]["secret"]
    assert_equal({ "type" => "registry", "options" => "mode=max,compression=zstd" }, config["builder"]["cache"])
    assert_equal true, config["boot"]["parallel_roles"]

    ENV["GITHUB_ACTIONS"] = "true"
    gha_config = YAML.safe_load(ERB.new(raw, trim_mode: "-").result)
    assert_equal({ "type" => "gha", "options" => "mode=max" }, gha_config["builder"]["cache"])
  ensure
    ENV["GITHUB_ACTIONS"] = prev
  end

  def test_init_writes_workflow_and_secrets_with_no_checks
    out, = init

    deploy = YAML.safe_load(read(".github/workflows/deploy.yml"))["jobs"]
    assert_equal ["deploy"], deploy.keys, "with no checks to wait for, the deploy builds the image itself"
    refute deploy["deploy"].key?("with")
    assert_equal "KAMAL_REGISTRY_PASSWORD=$KAMAL_REGISTRY_PASSWORD\nAPP_KEY=$APP_KEY\nMAIL_KEY=$MAIL_KEY\n", read(".kamal/secrets")
    assert_includes out, ".github/workflows/deploy.yml deploys with Solarbeam"
    assert_includes out, "1 left to fix", "only the unresolvable test domain should remain"
  end

  def test_init_loads_secrets_without_printing_them
    out, = init

    assert_equal "base64:a=b", secret("APP_KEY")
    assert_equal "re_123", secret("MAIL_KEY")
    assert_includes secret("KAMAL_SSH_KEY"), "OPENSSH PRIVATE KEY"
    refute_match(/base64:a=b|re_123|PRIVATE KEY/, out)
  end

  def test_init_authorizes_one_key_and_keeps_the_others
    File.write(authorized_keys, "ssh-ed25519 AAAA me\nssh-ed25519 BBBB solarbeam:acme/myapp\nssh-ed25519 CCCC solarbeam:acme/other")
    init

    lines = File.readlines(authorized_keys, chomp: true)
    assert_equal ["ssh-ed25519 AAAA me", "ssh-ed25519 CCCC solarbeam:acme/other"], lines.first(2)
    assert_equal 3, lines.size
    assert_match(/ solarbeam:acme\/myapp\z/, lines.last)
    assert_equal ["authorized_keys"], Dir.children(File.dirname(authorized_keys))
  end

  def test_init_stores_no_key_when_the_server_refuses
    out, ok = init(env: { "SSH_FAILS" => "1" })

    refute ok
    assert_includes out, "Permission denied"
    refute_path_exists "#{@fake}/secrets/KAMAL_SSH_KEY"
  end

  def test_init_twice_changes_nothing
    put ".github/workflows/ci.yml", CI
    init
    before = [read("config/deploy.yml"), read(".kamal/secrets"), read(".github/workflows/ci.yml"),
              secret("KAMAL_SSH_KEY"), File.read(authorized_keys)]
    init

    assert_equal before, [read("config/deploy.yml"), read(".kamal/secrets"), read(".github/workflows/ci.yml"),
                          secret("KAMAL_SSH_KEY"), File.read(authorized_keys)]
  end

  def test_init_adds_the_deploy_job_after_the_existing_checks
    put ".github/workflows/ci.yml", CI
    init

    ci = YAML.safe_load(read(".github/workflows/ci.yml"))
    assert_equal %w[lint test kamal-image], ci["jobs"]["deploy"]["needs"]
    assert_equal true, ci["jobs"]["deploy"]["with"]["prebuilt"]
    assert_equal ["#{Solarbeam::Workflow::BUILD}@main", nil], ci["jobs"]["kamal-image"].values_at("uses", "needs")
    assert_equal ci["jobs"]["deploy"].values_at("if", "permissions"), ci["jobs"]["kamal-image"].values_at("if", "permissions")
    assert_equal "write", ci["jobs"]["deploy"]["permissions"]["packages"]
    assert_equal "${{ github.event_name == 'pull_request' }}", ci["concurrency"]["cancel-in-progress"]
    assert_equal "ci-${{ github.ref }}", ci["concurrency"]["group"], "a pull request must not cancel a deploy"
    refute_path_exists "#{@repo}/.github/workflows/deploy.yml"
  end

  def test_init_leaves_a_workflow_it_cannot_extend
    text = "on: push\njobs:\n  test:\n    runs-on: ubuntu-latest\nenv:\n  A: b\n"
    put ".github/workflows/ci.yml", text
    out, = init

    assert_equal text, read(".github/workflows/ci.yml")
    assert_includes out, "Add this to the workflow"
  end

  def test_init_refuses_a_committed_env_file
    system("git", "-C", @repo, "add", ".env.deploy")
    out, ok = init

    refute ok
    assert_includes out, "committed to git"
    assert_empty Dir.children("#{@fake}/secrets")
  end

  def test_init_in_a_worktree_reads_the_main_checkouts_env_file
    git = ["git", "-C", @repo, "-c", "user.name=a", "-c", "user.email=a@b.invalid"]
    system(*git, "add", "Dockerfile")
    system(*git, "commit", "-qm", "App")
    system(*git, "worktree", "add", "-q", "#{@root}/tree", "-b", "deploy", err: File::NULL)
    main = @repo
    @repo = "#{@root}/tree"
    init

    assert_equal "base64:a=b", secret("APP_KEY")
    assert_path_exists "#{@repo}/config/deploy.yml"
    refute_path_exists "#{main}/config/deploy.yml"
  end

  def test_doctor_warns_when_stored_files_have_no_volume
    out, = init
    refute_includes out, "empty storage"

    put "go.mod", "require modernc.org/sqlite v1.0.0\n"
    out, = solarbeam("doctor")
    assert_includes out, "empty storage"

    put "config/deploy.yml", "#{read('config/deploy.yml')}\nvolumes:\n    - 'myapp_storage:/app/storage'\n"
    out, = solarbeam("doctor")
    refute_includes out, "empty storage"
  end

  def test_domain_defaults_to_the_shared_one
    solarbeam("init", env: { "SOLARBEAM_DOMAIN" => "apps.invalid" })

    assert_includes read("config/deploy.yml"), "host: myapp.apps.invalid"
  end

  def test_doctor_names_each_problem
    put "config/deploy.yml", "image: acme/myapp\nservers:\n  web:\n    - 100.95.17.80\nregistry:\n  password: [GHCR_TOKEN]\nproxy:\n  host: myapp.invalid\n"
    put ".kamal/secrets", "GHCR_TOKEN=$(grep GHCR_TOKEN .env.deploy)\n"
    put ".github/workflows/ci.yml", <<~YAML
      on: { push: { branches: [main] } }
      concurrency: { group: ci, cancel-in-progress: true }
      jobs:
        deploy:
          uses: husseymarcos/solarbeam/.github/workflows/deploy.yml@main
    YAML
    out, ok = solarbeam("doctor")

    refute ok
    ["not 100.95.17.80", "registry.password", "myapp.invalid must point", "secrets: inherit", "packages: write",
     "cancel-in-progress", "must define KAMAL_REGISTRY_PASSWORD", "GHCR_TOKEN from a file",
     "Missing repo secrets: GHCR_TOKEN, KAMAL_SSH_KEY", "image: acme/myapp/app"].each { |problem| assert_includes out, problem }
  end

  def test_doctor_accepts_a_file_as_the_fallback_for_the_environment
    put ".kamal/secrets", <<~'SH'
      A=$(printenv A || grep -m1 '^A=' .env.production | cut -d= -f2-)
      B=${B:-$(grep '^B=' .env.production)}
      C=$(grep '^C=' .env.production)
    SH
    out, = solarbeam("doctor")

    refute_match(/reads [AB] from a file/, out)
    assert_includes out, "reads C from a file"
  end

  def test_init_makes_a_service_name_kamal_accepts
    File.write("#{@fake}/bin/gh", GH.sub("Acme/MyApp", "Acme/My.App"))
    out, = init

    assert_includes read("config/deploy.yml"), "service: my-app\n"
    refute_includes out, "service in"
  end

  def test_init_builds_in_the_deploy_when_the_build_needs_secrets
    init
    put "config/deploy.yml", read("config/deploy.yml").sub("builder:\n", "builder:\n    secrets: [APP_KEY]\n")
    FileUtils.rm("#{@repo}/.github/workflows/deploy.yml")
    put ".github/workflows/ci.yml", CI
    out, = init

    jobs = YAML.safe_load(read(".github/workflows/ci.yml"))["jobs"]
    assert_equal %w[lint test deploy], jobs.keys
    assert_equal [%w[lint test], nil], jobs["deploy"].values_at("needs", "with")
    assert_includes out, "ci.yml deploys with Solarbeam"
  end

  def test_init_asks_for_the_same_secrets_in_both_files
    put ".kamal/secrets", "KAMAL_REGISTRY_PASSWORD=$KAMAL_REGISTRY_PASSWORD\nAPP_KEY=$APP_KEY\n"
    init

    assert_equal ["APP_KEY"], YAML.safe_load(ERB.new(read("config/deploy.yml"), trim_mode: "-").result)["env"]["secret"]
  end

  def test_init_loads_a_secret_of_several_lines_whole
    put ".env.deploy", "PEM=\"-----BEGIN KEY-----\nMIIEabc==\n-----END KEY-----\" # mine\nLAST=1\n"
    init

    assert_equal "-----BEGIN KEY-----\nMIIEabc==\n-----END KEY-----", secret("PEM")
    assert_equal %w[KAMAL_SSH_KEY LAST PEM], Dir.children("#{@fake}/secrets").sort
  end

  def test_init_refuses_names_github_would_change
    put ".env.deploy", "app_key=1\n"
    out, ok = init

    refute ok
    assert_includes out, "Rename app_key"
    refute_path_exists "#{@repo}/config/deploy.yml"
  end

  def test_an_optional_secret_can_be_left_without_a_value
    init
    put ".kamal/secrets", "#{read('.kamal/secrets')}EXTRA=$EXTRA\n"
    out, = init
    assert_includes out, "No value for EXTRA"
    assert_includes out, "Missing repo secrets: EXTRA"

    put ".github/workflows/deploy.yml", "#{read('.github/workflows/deploy.yml')}    with:\n      optional-secrets: EXTRA\n".gsub(/^ {4}with:\n {6}/, "        with:\n            ")
    out, = init
    refute_includes out, "EXTRA"
  end

  def test_doctor_finds_a_secret_the_config_uses_and_kamal_cannot_read
    init
    put "config/deploy.yml", "#{read('config/deploy.yml')}        - DB_PASSWORD:MAIN_PASSWORD\n"
    out, = solarbeam("doctor")

    assert_includes out, "config/deploy.yml uses MAIN_PASSWORD, which .kamal/secrets does not define"
  end

  def test_doctor_reads_dates_and_reports_a_config_it_cannot_read
    init
    config = read("config/deploy.yml")
    put "config/deploy.yml", "#{config}\nlabels:\n    since: 2026-01-01\n"
    out, = solarbeam("doctor")
    assert_includes out, "config/deploy.yml deploys to bulbasaur"

    ["#{config}\n<%= nope %>\n", "a: [\n", "- a\n"].each do |broken|
      put "config/deploy.yml", broken
      out, ok = solarbeam("doctor")
      refute ok
      assert_match(/\Asolarbeam: .*config\/deploy\.yml/, out)
    end
  end

  # Workflow rules, through its interface.

  def workflow(text)
    Solarbeam::Workflow.new("ci.yml", text, branch: "main")
  end

  def problems(text, build_secrets: false)
    workflow(text).problems(build_secrets: build_secrets).join("\n")
  end

  def test_which_workflows_run_on_a_push_to_main
    {
      "push" => true, "[push, pull_request]" => true, "pull_request" => false, "{push: }" => true,
      "{push: {branches: main}}" => true, "{push: {branches: ['**']}}" => true, "{push: {branches: ['ma*']}}" => true,
      "{push: {branches: ['*/x']}}" => false, "{push: {branches: ['**', '!main']}}" => false,
      "{push: {branches: ['release-[0-9]+']}}" => false, "{push: {branches-ignore: [main]}}" => false,
      "{push: {branches-ignore: ['dev/**']}}" => true, "{push: {tags: ['v*']}}" => false
    }.each do |trigger, runs|
      assert_equal runs, workflow("on: #{trigger}\njobs: {}\n").runs_on_push?, trigger
    end
  end

  def test_the_deploy_waits_only_for_checks_that_run_on_main
    conditions = {
      "github.event_name == 'pull_request'" => false, "${{ github.event_name == 'pull_request' && github.actor != 'bot' }}" => false,
      "github.ref != 'refs/heads/main'" => false, "github.ref_name == 'main' || github.event_name == 'pull_request'" => true,
      "github.actor != 'bot'" => true, "contains(github.actor, 'x') && github.event_name != 'push'" => false,
      "!(github.event_name == 'pull_request' || github.event_name == 'push' || github.ref_name == 'x')" => true
    }
    conditions.each do |condition, waits|
      ci = "on: push\njobs:\n  test:\n    runs-on: x\n  extra:\n    if: \"#{condition}\"\n  after:\n    needs: extra\n"
      extended = workflow(ci).with_deploy(build_secrets: false)
      needs = YAML.safe_load(extended.text)["jobs"]["deploy"]["needs"]
      assert_equal waits ? %w[test extra after kamal-image] : %w[test kamal-image], needs, condition
    end
  end

  def test_a_skipped_check_is_a_problem_and_an_uncertain_one_a_doubt
    deploy = "on: push\npermissions: write-all\njobs:\n  preview:\n    if: %s\n  deploy:\n    needs: preview\n" \
             "    uses: #{Solarbeam::Workflow::DEPLOY}@main\n    secrets: inherit\n"

    assert_includes problems(format(deploy, "github.event_name == 'pull_request'")), "waits for preview"
    uncertain = format(deploy, "github.actor != 'bot'")
    assert_empty problems(uncertain)
    assert_includes workflow(uncertain).doubts.join, "if preview is ever skipped"
    assert_includes workflow(uncertain.sub("    needs: preview\n", "")).doubts.join, "does not wait for preview"
  end

  def test_nothing_may_cancel_a_deploy
    prs = Solarbeam::Workflow::CANCEL_PRS_ONLY
    {
      "ci" => "", "{ group: ci, cancel-in-progress: false }" => "",
      "{ group: ci, cancel-in-progress: true }" => "cancel-in-progress",
      "{ group: \"ci-${{ github.ref }}\", cancel-in-progress: true }" => "cancel-in-progress",
      "{ group: ci, cancel-in-progress: \"#{prs}\" }" => "concurrency group",
      "{ group: \"ci-${{ github.ref }}\", cancel-in-progress: \"#{prs}\" }" => "",
      "{ group: \"${{ github.head_ref || github.run_id }}\", cancel-in-progress: true }" => ""
    }.each do |concurrency, problem|
      found = problems("on: push\npermissions: write-all\nconcurrency: #{concurrency}\njobs:\n  deploy:\n" \
                       "    uses: #{Solarbeam::Workflow::DEPLOY}@main\n    secrets: inherit\n")
      problem.empty? ? assert_empty(found, concurrency) : assert_includes(found, problem, concurrency)
    end
    job = "on: push\npermissions: write-all\njobs:\n  deploy:\n    uses: #{Solarbeam::Workflow::DEPLOY}@main\n" \
          "    secrets: inherit\n    concurrency: { group: x, cancel-in-progress: true }\n"
    assert_includes problems(job), "cancel-in-progress"
  end

  def test_extending_makes_the_concurrency_safe_or_gives_up
    jobs = "jobs:\n  test:\n    runs-on: x\n"
    block = "on: push\nconcurrency:\n  group: \"ci\" # all\n  cancel-in-progress: true # newest wins\n#{jobs}"
    text = workflow(block).with_deploy(build_secrets: false).text

    assert_includes text, "group: \"ci-${{ github.ref }}\" # all\n"
    assert_includes text, "cancel-in-progress: #{Solarbeam::Workflow::CANCEL_PRS_ONLY} # newest wins\n"
    assert_nil workflow("on: push\nconcurrency: { group: ci, cancel-in-progress: true }\n#{jobs}").with_deploy(build_secrets: false)
    assert_nil workflow("on: push\n#{jobs}  deploy:\n    runs-on: x\n").with_deploy(build_secrets: false), "the name is taken"
  end

  def test_a_prebuilt_image_must_come_from_a_build_the_deploy_waits_for
    text = workflow("on: push\njobs:\n  test:\n    runs-on: x\n").with_deploy(build_secrets: false).text

    assert_empty problems(text)
    assert_includes problems(text.sub(", kamal-image]", "]")), "must wait for a job that calls build.yml"
    assert_includes problems(text, build_secrets: true), "the build needs the app's secrets"
  end

  # The runner's half, with a fake Kamal.

  def deploy(secrets, optional: "", prebuilt: "false")
    kamal = "#{@fake}/bin/kamal"
    File.write(kamal, "#!/bin/sh\necho \"kamal $*\"\nenv > \"$FAKE/env\"\n")
    File.chmod(0o755, kamal)
    env = { "PATH" => "#{@fake}/bin:#{ENV.fetch('PATH')}", "FAKE" => @fake, "HOME" => "#{@fake}/runner",
            "REPO_SECRETS" => JSON.generate(secrets), "OPTIONAL_SECRETS" => optional, "PREBUILT" => prebuilt,
            "KAMAL_REGISTRY_PASSWORD" => "token", "GITHUB_SHA" => "0123456789", "GITHUB_STEP_SUMMARY" => "#{@fake}/summary" }
    out, status = Open3.capture2e(env, "bash", File.join(ROOT, ".github/actions/deploy/deploy.sh"), chdir: @repo, unsetenv_others: true)
    [out, status.success?]
  end

  def test_the_runner_gives_kamal_the_secrets_and_the_server
    put ".kamal/secrets", "KAMAL_REGISTRY_PASSWORD=$KAMAL_REGISTRY_PASSWORD\nPEM=$PEM\nEMPTY=$EMPTY\n"
    secrets = { "KAMAL_SSH_KEY" => "private\nkey", "PEM" => "it's\n$HOME `x`", "KAMAL_REGISTRY_PASSWORD" => "stale", "github_token" => "t" }
    out, ok = deploy(secrets, optional: "OTHER EMPTY")

    assert ok, out
    assert_equal "kamal deploy\n", out
    env = File.read("#{@fake}/env")
    assert_includes env, "PEM=it's\n$HOME `x`\n"
    assert_includes env, "KAMAL_REGISTRY_PASSWORD=token\n"
    refute_match(/KAMAL_SSH_KEY|REPO_SECRETS|private\nkey/, env)
    ssh = "#{@fake}/runner/.ssh"
    assert_equal "private\nkey\n", File.read("#{ssh}/bulbasaur")
    assert_equal 0o600, File.stat("#{ssh}/bulbasaur").mode & 0o777
    assert_includes File.read("#{ssh}/config"), "HostName #{Solarbeam::SERVER_IP}\n"
    assert_equal "#{Solarbeam::SERVER_IP} #{Solarbeam::SERVER_HOST_KEY}\n", File.read("#{ssh}/known_hosts")
    assert_includes File.read("#{@fake}/summary"), "0123456"

    out, = deploy(secrets, optional: "EMPTY", prebuilt: "true")
    assert_equal "kamal deploy --skip-push\n", out
  end

  def test_the_runner_and_doctor_miss_the_same_secrets
    put ".kamal/secrets", "  export A=$A\nB=\"$B\"\n# C=$C\nD=$(printenv D)\nE=$E\nKAMAL_REGISTRY_PASSWORD=$KAMAL_REGISTRY_PASSWORD\n"
    put ".github/workflows/deploy.yml", "on: push\njobs:\n  deploy:\n    uses: #{Solarbeam::Workflow::DEPLOY}@main\n    with:\n      optional-secrets: E\n"
    %w[KAMAL_SSH_KEY B].each { |name| File.write("#{@fake}/secrets/#{name}", "x") }

    out, ok = deploy({ "KAMAL_SSH_KEY" => "x", "B" => "x" }, optional: "E")
    refute ok
    assert_includes out, "Missing repo secrets: A D."
    refute_includes out, "kamal deploy"
    assert_includes solarbeam("doctor").first, "Missing repo secrets: A, D\n"
  end

  def test_the_runner_stops_without_an_ssh_key
    out, ok = deploy({ "A" => "x" })

    refute ok
    assert_includes out, "no KAMAL_SSH_KEY"
  end

  def github(path)
    YAML.safe_load(File.read(File.join(ROOT, ".github", path)))
  end

  def test_the_workflow_calls_the_deploy_as_the_cli_expects
    job = github("workflows/deploy.yml")["jobs"]["deploy"]
    step = job["steps"].find { |candidate| candidate["uses"].to_s.include?("actions/deploy@") }

    assert_equal Solarbeam::Doctor::DEPLOY_JOB, job["name"], "doctor finds past deploys by it"
    assert_equal github("actions/deploy/action.yml")["inputs"].keys, step["with"].keys
  end

  def test_everything_uses_the_same_kamal
    versions = %w[build deploy].map do |name|
      github("workflows/#{name}.yml")[true]["workflow_call"]["inputs"]["kamal-version"]["default"]
    end
    versions += github("workflows/ci.yml")["jobs"]["kamal"]["steps"].filter_map { |step| step.dig("with", "kamal-version") }

    assert_equal [3, 1], [versions.size, versions.uniq.size]
  end

  def test_build_workflows_expose_the_github_actions_cache_runtime
    build_steps = github("workflows/build.yml")["jobs"]["build"]["steps"]
    deploy_steps = github("workflows/deploy.yml")["jobs"]["deploy"]["steps"]

    assert build_steps.any? { |step| step["uses"] == "crazy-max/ghaction-github-runtime@v4" }
    runtime = deploy_steps.find { |step| step["uses"] == "crazy-max/ghaction-github-runtime@v4" }
    assert_equal "${{ !inputs.prebuilt }}", runtime&.fetch("if", nil)
  end
end
