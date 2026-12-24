#!/usr/bin/env bash
# Deploys the app in the current directory to bulbasaur. action.yml sets
# REPO_SECRETS, OPTIONAL_SECRETS, PREBUILT and KAMAL_REGISTRY_PASSWORD.
set -euo pipefail

ssh_key="$(jq -r '.KAMAL_SSH_KEY // empty' <<< "$REPO_SECRETS")"
if [ -z "$ssh_key" ]; then
    echo "::error::This repo has no KAMAL_SSH_KEY secret. See the Solarbeam README."
    exit 1
fi

# Each repo secret becomes an environment variable, which .kamal/secrets reads
# (APP_KEY=$APP_KEY).
exports="$(jq -r 'to_entries[]
    | select(.key | test("^[A-Z_][A-Z0-9_]*$"))
    | select(.key != "KAMAL_SSH_KEY" and .key != "KAMAL_REGISTRY_PASSWORD")
    | "export \(.key)=\(.value | @sh)"' <<< "$REPO_SECRETS")"
unset REPO_SECRETS
eval "$exports"
unset exports

# A secret with no value would deploy blank: stop instead. AppSecrets in
# bin/solarbeam reads the names the same way.
names="$(sed -nE 's/^[[:space:]]*(export[[:space:]]+)?([A-Za-z_][A-Za-z0-9_]*)=.*/\2/p' .kamal/secrets | sort -u)"
missing=""
for name in $names; do
    case " $OPTIONAL_SECRETS " in *" $name "*) continue ;; esac
    [ -n "$(printenv "$name")" ] || missing="$missing $name"
done
if [ -n "$missing" ]; then
    echo "::error::Missing repo secrets:$missing. Add them under Settings > Secrets and variables > Actions."
    exit 1
fi

install -d -m 700 ~/.ssh
(umask 077 && printf '%s\n' "$ssh_key" > ~/.ssh/bulbasaur)
unset ssh_key
cat >> ~/.ssh/config <<'EOF'
Host bulbasaur
    HostName 178.105.175.165
    User root
    IdentityFile ~/.ssh/bulbasaur
    IdentitiesOnly yes
EOF
echo '178.105.175.165 ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIE4Exz5SQoDpcKdfMNX/hatIOw/SgEGnsBNvUBrfZM/3' >> ~/.ssh/known_hosts

if [ "$PREBUILT" = true ]; then
    kamal deploy --skip-push
else
    kamal deploy
fi
echo "Deployed \`${GITHUB_SHA::7}\` to bulbasaur." >> "$GITHUB_STEP_SUMMARY"
