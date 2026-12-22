#!/bin/bash
set -uo pipefail
export PATH="$HOME/.local/bin:$PATH"

mkdir -p "$HOME/.ssh" "$HOME/workspace"
chmod 700 "$HOME/.ssh"
for key in id_personal id_work; do
  [ -f "/etc/claude/ssh/$key" ] && install -m 600 "/etc/claude/ssh/$key" "$HOME/.ssh/$key"
done
install -m 644 /etc/claude/config/ssh_config "$HOME/.ssh/config"
install -m 644 /etc/claude/config/known_hosts "$HOME/.ssh/known_hosts"

if ! command -v claude >/dev/null; then
  curl -fsSL https://claude.ai/install.sh | bash
fi

clone() {
  [ -d "$HOME/workspace/$1/.git" ] && return
  git clone "$2" "$HOME/workspace/$1" || echo "clone of $1 failed; will retry on next pod start"
}
clone cookbooks git@github.com:spicyFajitas/cookbooks.git
clone calcguard git@github.com:spicyFajitas/calcguard-notes.git
clone devops git@github-afultoncg:CalcGuard/devops.git

cd "$HOME/workspace"
while true; do
  claude remote-control --name homelab-claude
  echo "claude remote-control exited ($?); restarting in 30s"
  sleep 30
done
