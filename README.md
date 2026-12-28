<p align="center">
  <img src="brand/solarbeam-icon.png" alt="Solarbeam" width="160" />
</p>

<h1 align="center">Solarbeam</h1>

<p align="center">
  <strong>Merge to <code>main</code>, and the app is live on bulbasaur.</strong><br/>
  GitHub Actions · Kamal · GHCR
</p>

---

Solarbeam is a reusable GitHub Actions workflow that every app on bulbasaur calls once its tests pass, plus an optional one that builds the image while they run. It installs Kamal, joins bulbasaur's tailnet with the run's short-lived OIDC identity, loads the app's secrets and runs `kamal deploy` over Tailscale SSH. Kamal then builds the image on the runner if it is not built yet, pushes it to GHCR and swaps the new container in behind kamal-proxy, which serves all the apps.

## Let an agent do it

Clone this repo, build the CLI with [Blood](https://github.com/anomalyco/blood), and link the CLI and its skill once:

```sh
(cd blood && blood build --release -o ../bin/solarbeam)
mkdir -p ~/.local/bin ~/.agents/skills ~/.claude/skills
ln -sf "$PWD/bin/solarbeam" ~/.local/bin/solarbeam
ln -sf "$PWD/skills/solarbeam" ~/.agents/skills/solarbeam
ln -sf "$PWD/skills/solarbeam" ~/.claude/skills/solarbeam
```

Then, in any app, tell the agent **"set up CI/CD with Solarbeam"**. It sets everything up, merges the PR and follows the first deploy until the app is live. It stops at most once, for what only you have, such as a third-party API key. `git pull` here updates both.

## Add an app yourself

Build the CLI once. It needs [Blood](https://github.com/anomalyco/blood) and a logged-in [`gh`](https://cli.github.com):

```sh
git clone https://github.com/husseymarcos/solarbeam
cd solarbeam/blood && blood build --release -o ../bin/solarbeam
ln -sf "$PWD/../bin/solarbeam" ~/.local/bin/solarbeam
```

Then, in an app that has a `Dockerfile` and answers 200 at `/up`, put its secrets in a gitignored `.env.deploy` and run (from a worktree, `init` also finds the file in the main checkout):

```sh
solarbeam init --domain myapp.example.com
git add .github .kamal config && git commit -m "Deploy with Solarbeam" && git push
```

**Before pushing, add `volumes` to `config/deploy.yml` if the app keeps SQLite or uploads.** Without it every deploy starts with empty storage. `doctor` warns when it notices.

`init` writes `config/deploy.yml`, `.kamal/secrets` and the deploy job, and loads the secrets into the repo. There is no SSH key to create: the deploy job authenticates to the tailnet with its short-lived OIDC identity, which is why it carries `id-token: write`. Files and secrets that already exist are left alone, so it is safe to run again.

`solarbeam doctor` checks the setup, DNS included, and says what is missing. `init` ends with it.

**Skip DNS too.** Point a wildcard such as `*.apps.example.com` at `178.105.175.165` and export `SOLARBEAM_DOMAIN=apps.example.com`. Every app then gets `<repo>.apps.example.com` without `--domain`.

**Change a secret** with `gh secret set NAME`, since `init` never overwrites one. **Still have a `KAMAL_SSH_KEY` secret** from before the move to Tailscale? It is no longer used: delete it with `gh secret delete KAMAL_SSH_KEY`. `doctor` reminds you while it is there.

### What `init` sets up

`init` only writes what is missing, so its output is the reference: run it, then read or edit the files. Each part is there for a reason:

- **`config/deploy.yml`** lists `bulbasaur` as the only server, because runners know no other name, and reads the registry password from `KAMAL_REGISTRY_PASSWORD`. `app_port` comes from the Dockerfile's `EXPOSE`, `env.secret` lists each secret the container gets, and `builder.cache` uses GitHub Actions' datacenter-local cache (`type: gha`) in CI with a `zstd`-compressed GHCR fallback for local deploys.
- **`.kamal/secrets`** reads every secret from the environment (`APP_KEY=$APP_KEY`), because a runner has no `.env` files.
- **Repo secrets:** every name in `.kamal/secrets` except `KAMAL_REGISTRY_PASSWORD`, which Solarbeam fills with the run's `GITHUB_TOKEN`. Names must be in capitals, as GitHub stores them.
- **The deploy job** goes in the CI workflow and waits for every job that runs on `main`. It carries `packages: write` and `id-token: write`: the first pushes the image, the second lets the runner join the tailnet. It skips the ones that only run on pull requests: GitHub would skip the deploy along with them. If branch protection already requires PR checks, you can keep CI on `pull_request` only and run a single `deploy.yml` job on `push` to `main` (skipping both duplicate test runs and the `kamal-image` -> `deploy` job handoff).
- **The `kamal-image` job** builds the image next to the tests, to save the time they take. The deploy job then has `prebuilt: true`. `init` leaves both out when the build needs the app's secrets.
- **`concurrency`** in that workflow must never cancel a run on `main`, because a deploy killed halfway leaves Kamal's lock on bulbasaur. Pull requests need a group of their own too: in a shared one, the newer run cancels the deploy.

    ```yaml
    concurrency:
        group: ci-${{ github.ref }}
        cancel-in-progress: ${{ github.event_name == 'pull_request' }}
    ```

- **DNS:** point the app's domain at `178.105.175.165` yourself. kamal-proxy gets the certificate on the first deploy.

When `init` cannot extend the CI workflow safely, it prints the jobs for you to add. `doctor` checks them by the same rules.

## Inputs

| Input | Default | Meaning |
| --- | --- | --- |
| `kamal-version` | `2.12.0` | Kamal gem version used for the deploy |
| `optional-secrets` | none | Space-separated names in `.kamal/secrets` that may be left unset |
| `prebuilt` | `false` | `build.yml` already pushed this commit's image, so only deploy it |
| `tailscale-client-id` | (see `deploy.yml`) | Tailscale federated identity client ID. Not a secret |
| `tailscale-audience` | (see `deploy.yml`) | Audience for the runner's OIDC token when joining the tailnet. Not a secret |

## Good to know

- **One Kamal version for every app.** All the apps share bulbasaur's kamal-proxy, so bump `kamal-version` here, in `deploy.yml`, `build.yml` and `ci.yml`, rather than per app. The proxy is v0.9.2, and Kamal 2.12 is the newest version that accepts it. Kamal 2.13 needs v0.10.5, so before moving past 2.12, run `kamal proxy reboot` once from any app's checkout. Every app blips for a few seconds while the proxy restarts.
- **An image is not a deploy.** With `build.yml`, a commit that fails its tests still leaves an image in GHCR, tagged with its SHA and `latest`. It never reaches bulbasaur, because the deploy job waits for the tests and pulls by SHA.
- **Build secrets.** `build.yml` gets none of the app's secrets. If `config/deploy.yml` has `builder.secrets`, leave `prebuilt` off and let the deploy job build.
- **Missing secrets stop the deploy.** Every name `.kamal/secrets` defines needs a value unless `optional-secrets` lists it, so a blank key never reaches production.
- **Image packages created outside Actions.** GHCR rejects the runner if the image was first pushed by hand, and GitHub has no API to grant access. Use a name nobody has pushed, such as `image: husseymarcos/myapp/app`: the deploy creates that package with the access it needs. `init` already does this.
- **A stuck deploy lock.** If a run was cancelled mid-deploy, release Kamal's lock from a checkout of the app with `kamal lock release`.
- **No SSH key is stored anywhere.** The deploy job joins the tailnet as an ephemeral `tag:ci` node through workload identity federation, locked in Tailscale to this workflow (`job_workflow_ref`) on `main`, then SSHes to bulbasaur (`tag:server`) as root over Tailscale SSH. The one-time tailnet setup behind it: tags `tag:ci` and `tag:server` (the latter on bulbasaur), an SSH rule `tag:ci -> tag:server` as root with check mode off, and a federated identity for the GitHub issuer with the Auth Keys Write scope limited to `tag:ci`. To cut deploys off, delete that SSH rule or the identity. Regular SSH to bulbasaur's public IP keeps working as a way in if Tailscale is down.
