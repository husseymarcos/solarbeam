# frozen_string_literal: true

require "minitest/autorun"
require "fileutils"
require "open3"
require "tmpdir"
require "yaml"

BIN = File.expand_path("../bin/solarbeam", __dir__)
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

    config = YAML.safe_load(read("config/deploy.yml"))
    assert_equal ["myapp", "acme/myapp/app", ["bulbasaur"]], config.values_at("service", "image", "servers")
    assert_equal ["myapp.invalid", 8000], config["proxy"].values_at("host", "app_port")
    assert_equal %w[APP_KEY MAIL_KEY], config["env"]["secret"]
    assert_equal({ "type" => "registry", "options" => "mode=max" }, config["builder"]["cache"])
    assert_equal true, config["boot"]["parallel_roles"]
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
    assert_equal ["#{Solarbeam::BUILD_WORKFLOW}@main", nil], ci["jobs"]["kamal-image"].values_at("uses", "needs")
    assert_equal ci["jobs"]["deploy"].values_at("if", "permissions"), ci["jobs"]["kamal-image"].values_at("if", "permissions")
    assert_equal "write", ci["jobs"]["deploy"]["permissions"]["packages"]
    assert_equal "${{ github.event_name == 'pull_request' }}", ci["concurrency"]["cancel-in-progress"]
    refute_path_exists "#{@repo}/.github/workflows/deploy.yml"
  end

  def test_init_leaves_a_workflow_it_cannot_extend
    text = "on: push\njobs:\n  test:\n    runs-on: ubuntu-latest\nenv:\n  A: b\n"
    put ".github/workflows/ci.yml", text
    out, = init

    assert_equal text, read(".github/workflows/ci.yml")
    assert_includes out, "Add these jobs"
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

  def test_the_cli_and_the_workflow_agree_on_the_server
    workflow = File.read(File.expand_path("../.github/workflows/deploy.yml", __dir__))

    assert_includes workflow, "HostName #{Solarbeam::SERVER_IP}"
    assert_includes workflow, "#{Solarbeam::SERVER_IP} #{Solarbeam::SERVER_HOST_KEY}"
  end

  def test_build_and_deploy_use_the_same_kamal
    versions = %w[build deploy].map do |name|
      workflow = YAML.safe_load(File.read(File.expand_path("../.github/workflows/#{name}.yml", __dir__)))
      workflow[true]["workflow_call"]["inputs"]["kamal-version"]["default"]
    end

    assert_equal 1, versions.uniq.size
  end
end
