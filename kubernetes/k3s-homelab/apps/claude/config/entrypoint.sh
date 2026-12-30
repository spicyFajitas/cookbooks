#!/bin/bash
set -euo pipefail
export PATH="$HOME/.local/bin:$PATH"

mkdir -p "$HOME/.ssh" "$HOME/workspace"
chmod 700 "$HOME/.ssh"
for key in id_personal id_work; do
  [ -f "/etc/claude/ssh/$key" ] && install -m 600 "/etc/claude/ssh/$key" "$HOME/.ssh/$key"
done
install -m 644 /etc/claude/config/ssh_config "$HOME/.ssh/config"
install -m 644 /etc/claude/config/known_hosts "$HOME/.ssh/known_hosts"

clone() {
  [ -d "$HOME/workspace/$1/.git" ] && return
  git clone "$2" "$HOME/workspace/$1" || echo "clone of $1 failed; will retry on next pod start"
}
clone cookbooks git@github.com:spicyFajitas/cookbooks.git
clone calcguard git@github.com:spicyFajitas/calcguard-notes.git
clone devops git@github-afultoncg:CalcGuard/devops.git

cd "$HOME/workspace"
codex --version
if ! codex login status >/dev/null 2>&1; then
  echo "Waiting for ChatGPT login. Run codex login --device-auth via kubectl exec."
  until codex login status >/dev/null 2>&1; do
    sleep 10
  done
fi

# Keep the standard local control socket available for 'codex remote-control pair'.
exec codex app-server --listen unix:// --remote-control
