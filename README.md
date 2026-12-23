<p align="center">
  <img src="brand/solarbeam-icon.png" alt="Solarbeam" width="160" />
</p>

<h1 align="center">Solarbeam</h1>

<p align="center">
  <strong>Merge to <code>main</code>, and the app is live on bulbasaur.</strong><br/>
  GitHub Actions · Kamal · GHCR
</p>

---

Solarbeam is one reusable GitHub Actions workflow that every app on bulbasaur calls once its tests pass. It installs Kamal, connects to bulbasaur, loads the app's secrets and runs `kamal deploy`. Kamal then builds the image on the runner, pushes it to GHCR and swaps the new container in behind kamal-proxy, which serves all the apps.

## Let an agent do it

Clone this repo and link the CLI and its skill once:

```sh
mkdir -p ~/.local/bin ~/.agents/skills ~/.claude/skills
ln -s "$PWD/bin/solarbeam" ~/.local/bin/solarbeam
ln -s "$PWD/skills/solarbeam" ~/.agents/skills/solarbeam
ln -s "$PWD/skills/solarbeam" ~/.claude/skills/solarbeam
```

Then, in any app, tell the agent **"set up CI/CD with Solarbeam"**. It sets everything up, merges the PR and follows the first deploy until the app is live. It stops at most once, for what only you have, such as a third-party API key. `git pull` here updates both.

## Add an app yourself

Install the CLI once. It needs Ruby, a logged-in [`gh`](https://cli.github.com) and `ssh bulbasaur` working:

```sh
curl -fsSL https://raw.githubusercontent.com/husseymarcos/solarbeam/main/bin/solarbeam -o ~/.local/bin/solarbeam
chmod +x ~/.local/bin/solarbeam
```

Then, in an app that has a `Dockerfile` and answers 200 at `/up`, put its secrets in a gitignored `.env.deploy` and run (from a worktree, `init` also finds the file in the main checkout):

```sh
solarbeam init --domain myapp.example.com
git add .github .kamal config && git commit -m "Deploy with Solarbeam" && git push
```

**Before pushing, add `volumes` to `config/deploy.yml` if the app keeps SQLite or uploads.** Without it every deploy starts with empty storage. `doctor` warns when it notices.

`init` writes `config/deploy.yml`, `.kamal/secrets` and the deploy job, loads the secrets into the repo, and gives it its own SSH key for bulbasaur. The private key goes straight to GitHub and is not kept on your machine. Files and secrets that already exist are left alone, so it is safe to run again.

`solarbeam doctor` checks the setup, DNS included, and says what is missing. `init` ends with it.

**Skip DNS too.** Point a wildcard such as `*.apps.example.com` at `178.105.175.165` and export `SOLARBEAM_DOMAIN=apps.example.com`. Every app then gets `<repo>.apps.example.com` without `--domain`.

**Change a secret** with `gh secret set NAME`, since `init` never overwrites one. **Replace the SSH key** with `gh secret delete KAMAL_SSH_KEY && solarbeam init`, which also removes the old key from bulbasaur.

<details>
<summary>What <code>init</code> sets up, to do it by hand</summary>

1. **`config/deploy.yml`.** Give the app its own `service`, `image` and `proxy.host`:

    ```yaml
    service: myapp
    image: husseymarcos/myapp/app

    servers:
        - bulbasaur

    proxy:
        ssl: true
        host: myapp.example.com

    registry:
        server: ghcr.io
        username: husseymarcos
        password:
            - KAMAL_REGISTRY_PASSWORD

    builder:
        arch: amd64
        cache:
            type: registry
            options: mode=max

    boot:
        parallel_roles: true
    ```

2. **`.kamal/secrets`.** Read every secret from the environment, the registry password included:

    ```sh
    KAMAL_REGISTRY_PASSWORD=$KAMAL_REGISTRY_PASSWORD
    APP_KEY=$APP_KEY
    ```

3. **Repo secrets,** under Settings > Secrets and variables > Actions. Add `KAMAL_SSH_KEY`, the bulbasaur deploy key, and every other name in `.kamal/secrets`. Skip `KAMAL_REGISTRY_PASSWORD`: Solarbeam fills it with the run's `GITHUB_TOKEN`. To load them all from a dotenv file, run `gh secret set -f .env.production`.

4. **A deploy job** in the CI workflow that runs the tests:

    ```yaml
    deploy:
        needs: [test]
        if: github.ref == 'refs/heads/main'
        permissions:
            contents: read
            packages: write
        uses: husseymarcos/solarbeam/.github/workflows/deploy.yml@main
        secrets: inherit
    ```

    That workflow must not cancel runs on `main`, because a deploy killed halfway leaves Kamal's lock on bulbasaur. Cancel only pull request runs:

    ```yaml
    concurrency:
        group: ci-${{ github.ref }}
        cancel-in-progress: ${{ github.event_name == 'pull_request' }}
    ```

    To save the time the tests take, build the image next to them. Add this job, then add `kamal-image` to the deploy job's `needs` and `with: { prebuilt: true }` to the job:

    ```yaml
    kamal-image:
        if: github.ref == 'refs/heads/main'
        permissions:
            contents: read
            packages: write
        uses: husseymarcos/solarbeam/.github/workflows/build.yml@main
    ```

    `init` adds both jobs when the workflow already has checks.

5. **DNS.** Point the app's domain at `178.105.175.165`. kamal-proxy gets the certificate on the first deploy.

</details>

## Inputs

| Input | Default | Meaning |
| --- | --- | --- |
| `kamal-version` | `2.12.0` | Kamal gem version used for the deploy |
| `optional-secrets` | none | Space-separated names in `.kamal/secrets` that may be left unset |
| `prebuilt` | `false` | `build.yml` already pushed this commit's image, so only deploy it |

## Good to know

- **One Kamal version for every app.** All the apps share bulbasaur's kamal-proxy, so bump `kamal-version` here, in both `deploy.yml` and `build.yml`, rather than per app. The proxy is v0.9.2, and Kamal 2.12 is the newest version that accepts it. Kamal 2.13 needs v0.10.5, so before moving past 2.12, run `kamal proxy reboot` once from any app's checkout. Every app blips for a few seconds while the proxy restarts.
- **An image is not a deploy.** With `build.yml`, a commit that fails its tests still leaves an image in GHCR, tagged with its SHA and `latest`. It never reaches bulbasaur, because the deploy job waits for the tests and pulls by SHA.
- **Build secrets.** `build.yml` gets none of the app's secrets. If `config/deploy.yml` has `builder.secrets`, leave `prebuilt` off and let the deploy job build.
- **Missing secrets stop the deploy.** Every name `.kamal/secrets` defines needs a value unless `optional-secrets` lists it, so a blank key never reaches production.
- **Image packages created outside Actions.** GHCR rejects the runner if the image was first pushed by hand, and GitHub has no API to grant access. Use a name nobody has pushed, such as `image: husseymarcos/myapp/app`: the deploy creates that package with the access it needs. `init` already does this.
- **A stuck deploy lock.** If a run was cancelled mid-deploy, release Kamal's lock from a checkout of the app with `kamal lock release`.
- **`KAMAL_SSH_KEY` is root on bulbasaur.** Any workflow in a repo that holds it can run anything on the server. `init` labels each key `solarbeam:<owner>/<repo>` in bulbasaur's `authorized_keys`; delete that line to cut one repo off.
