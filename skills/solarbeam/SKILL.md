---
name: solarbeam
description: Set up CI/CD with Solarbeam, so every merge to main deploys the app to bulbasaur with Kamal. Use when asked to configure CI/CD, automatic deploys or Solarbeam in a repo ("configurar CI/CD con solarbeam"), to move a hand-run Kamal deploy to it, or to fix a failing Solarbeam deploy.
---

# Solarbeam

Work **hands-off**: the user typed one line and expects a live app back. That line covers the whole run: the branch, the repo secrets, the DNS record, the PR, its squash merge once CI is green, and the first deploy. Decide, act, and report the decisions at the end.

## The one question

Only the user can supply these. Finish every other step you can first, then ask for all that remain in a single message:

- A third-party credential found in none of the places step 3 lists.
- The domain, when step 1 leaves two or more candidates or none.
- DNS you cannot edit, or a name that already serves something other than bulbasaur. Give the exact record: type, name, `178.105.175.165`.
- A step that would delete or overwrite production data.

For credentials use a private input tool such as `request_secret` when there is one. Otherwise ask the user to add the named lines to `.env.deploy`.

## Steps

### 1. Learn the app

Run `git fetch` and work in a new worktree from the remote default branch: the local checkout may be weeks behind or hold someone's unfinished work.

**Already set up?** If a workflow there calls `husseymarcos/solarbeam` and its last deploy succeeded, run `solarbeam doctor`, check that the site answers, report, and stop.

Read the Dockerfile, the existing `config/deploy.yml`, `.kamal/secrets`, CI and `.env*.example`, then what already runs:

```sh
ssh bulbasaur 'docker ps --format "{{.Names}}"; docker volume ls -q; docker exec kamal-proxy kamal-proxy list'
```

- **Domain:** take the first that exists: `proxy.host`, a production URL in the repo, the entry in `vercel domains ls` named after the app.
- **New or live:** the app is *live* if its containers run on bulbasaur. A live app keeps its `service`, volume names, domain and secret values.
- **CLI:** if `solarbeam --help` fails, install it as the [README](https://github.com/husseymarcos/solarbeam#add-an-app-yourself) says.
- **GitHub:** if the repo has no remote, create a private one.

Done when you can name the domain, port, storage path, process roles and every secret.

### 2. Make it deployable

Add whatever is missing:

- A Dockerfile that builds for amd64 and has `EXPOSE`. Keep builds fast under `mode=max` caching: add a `.dockerignore` (`.git`, `node_modules`, `storage`, `*_test.go`), copy only frontend files before running `npm run build` so backend-only commits reuse that layer, and remove compiler caches (such as `rm -rf /root/.cache/go-build`) in the final app-compile `RUN` so they are not exported every commit.
- `/up` answering 200 without login.
- Migrations that run when the web role starts, and only there.
- A CI workflow that runs the repo's own tests and linters on pull requests (and on pushes to the default branch, unless branch protection already requires PR checks — in which case a `cd.yml` triggered only on `push` to the default branch avoids re-running tests and the `kamal-image` -> `deploy` job handoff). Add it before `init`, which hangs the deploy job off it.

Done when the image builds and its container answers 200 at `/up` locally. If Docker is unavailable here, say so in the report and let the first deploy prove it.

### 3. Gather the secrets

Put them in `.env.deploy`, after confirming git ignores it. Secrets only: `init` turns every line into a repo secret, and plain settings belong in `env.clear`. Move values by pipe or file so none is ever printed.

For each secret take the first source that has it:

1. `gh secret list`: already set, nothing to do.
2. The live container: `ssh bulbasaur docker exec <container> printenv NAME`.
3. `.env.deploy` or `.env.production`, here or in the main checkout; for Rails, `config/master.key`.
4. Generated, for keys the app itself owns, such as `APP_KEY`, and only when the app is new. Replacing one on a live app logs everyone out and makes encrypted data unreadable.

Development `.env` values stay in development. A third-party key found only there goes in the one question.

### 4. Run init

```sh
solarbeam init --domain <domain>
```

It writes only the files that are missing. Complete `config/deploy.yml` yourself:

- **`volumes`:** `<service>_storage:<absolute storage path>` whenever the app keeps SQLite or uploads. Without it every deploy starts empty.
- **`env.clear`:** production settings, including the app URL and a database path inside the volume.
- **`servers`:** a role for each worker or scheduler the app has, all on `bulbasaur`.
- **`proxy.hosts`:** apex plus `www`, for an apex domain.
- **`service`, volume and domain:** used by no other app from step 1.

An existing Kamal setup also needs `image: <owner>/<repo>/app`, because GHCR rejects the runner on a package pushed by hand, and `.kamal/secrets` lines of the form `NAME=$NAME`.

In CI, `init` adds two jobs: `kamal-image` builds the image with `build.yml` while the tests run, and `deploy` ships it with `prebuilt: true`. The deploy job also gets `id-token: write`, which the runner needs to join the tailnet with its OIDC identity — there is no SSH key to create or store. If you later add `builder.secrets`, drop `kamal-image` and `prebuilt`, because `build.yml` gets none of the app's secrets. When `init` prints the jobs instead of adding them, put them in the CI workflow yourself and list every check in the deploy job's `needs`, except those that only run on pull requests.

`husseymarcos/liquida` is a complete example: Go, SQLite, worker and scheduler.

### 5. Point the domain

If the domain is in `vercel domains ls` with Vercel nameservers and `vercel dns ls <domain>` has no A, AAAA, ALIAS or CNAME record for that name, add one for each host:

```sh
vercel dns add <domain> <subdomain, or @ for the apex> A 178.105.175.165
```

Leave every other record as it is.

### 6. Get to Ready

Run `solarbeam doctor` until it ends in `Ready` and every `!` line is resolved or explained in the report. A record you just added can take a few minutes to show.

### 7. Ship

1. Open the PR following the repo's and the user's PR rules.
2. For a live app with SQLite, back it up first and check that it prints `ok`:

    ```sh
    ssh bulbasaur python3 - <<'PY'
    import os, sqlite3, time
    app, volume, path = "<service>", "<volume>", "<path of the .sqlite file inside the volume>"
    os.umask(0o077)
    os.makedirs("/root/backups", exist_ok=True)
    target = f"/root/backups/{app}-{time.strftime('%Y%m%d-%H%M%S')}.sqlite"
    source = sqlite3.connect(f"file:/var/lib/docker/volumes/{volume}/_data/{path}?mode=ro", uri=True)
    copy = sqlite3.connect(target)
    source.backup(copy)
    print(target, copy.execute("pragma integrity_check").fetchone()[0])
    PY
    ```

3. Squash-merge once CI is green. If branch protection needs someone's review, that joins the one question.
4. Follow the run on the default branch to its end. On failure read its log, fix the cause and ship again.

Done when the deploy job succeeded, `https://<domain>/up` answers 200, the home page loads, every role runs the merged commit, and their logs are free of errors. For a live app, its data is still there too.

### 8. Report

In the user's language and in a few lines: the URL, what you verified, the decisions you made for them, the backup path, and anything left. From now on a merge to the default branch deploys.

## Shared server

bulbasaur hosts other apps. Touch only this app's containers and volumes, and leave kamal-proxy (and bulbasaur's `tag:server` tag) running as it is. If a deploy reports a lock, confirm that no run is in progress before `kamal lock release`.
