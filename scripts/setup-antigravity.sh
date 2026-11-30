#!/bin/bash
set -euo pipefail
# Official bootstrapper, downloaded at setup time; no vendor executable is committed.
task_installer="$(mktemp -t quotabar-agy-installer)"
trap 'rm -f "$task_installer"' EXIT
curl -fLsS https://antigravity.google/cli/install.sh -o "$task_installer"
bash "$task_installer" --dir "$HOME/.local/bin"
echo '次に ~/.local/bin/agy を起動し、Googleアカウントでログインしてください。'
