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

## Add an app

1. **`config/deploy.yml`.** Give the app its own `service`, `image` and `proxy.host`:

    ```yaml
    service: myapp
    image: husseymarcos/myapp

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

5. **DNS.** Point the app's domain at `178.105.175.165`. kamal-proxy gets the certificate on the first deploy.

## Inputs

| Input | Default | Meaning |
| --- | --- | --- |
| `kamal-version` | `2.12.0` | Kamal gem version used for the deploy |
| `optional-secrets` | none | Space-separated names in `.kamal/secrets` that may be left unset |

## Good to know

- **One Kamal version for every app.** All the apps share bulbasaur's kamal-proxy, so bump `kamal-version` here rather than per app. The proxy is v0.9.2, and Kamal 2.12 is the newest version that accepts it. Kamal 2.13 needs v0.10.5, so before moving past 2.12, run `kamal proxy reboot` once from any app's checkout. Every app blips for a few seconds while the proxy restarts.
- **Missing secrets stop the deploy.** Every name `.kamal/secrets` defines needs a value unless `optional-secrets` lists it, so a blank key never reaches production.
- **Image packages created outside Actions.** If the app's GHCR package existed before its first Solarbeam deploy, open the package settings, find Manage Actions access, and give the repo Write. Packages that Solarbeam creates don't need this.
- **A stuck deploy lock.** If a run was cancelled mid-deploy, release Kamal's lock from a checkout of the app with `kamal lock release`.
- **`KAMAL_SSH_KEY` is root on bulbasaur.** Any workflow in a repo that holds it can run anything on the server.
