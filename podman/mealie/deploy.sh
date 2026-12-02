#!/usr/bin/env bash
# Runs on the droplet as `apps`, fed over SSH by .github/workflows/mealie-deploy.yml
# after it copies the unit files to ~/deploy/mealie.
set -euo pipefail
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"

src="$HOME/deploy/mealie"
dst="$HOME/.config/containers/systemd"
backups="$HOME/backups"
units=(mealie.pod mealie.container cloudflared.container)

changed=0
for u in "${units[@]}"; do
  cmp -s "$src/$u" "$dst/$u" || changed=1
done
if [[ $changed -eq 0 ]] && systemctl --user is-active --quiet mealie.service cloudflared.service; then
  echo "No changes, already running."
  exit 0
fi

podman secret exists cloudflared-token || { echo "Missing podman secret cloudflared-token (see podman/mealie/readme.md)" >&2; exit 1; }

for image in $(sed -n 's/^Image=//p' "$src"/*.container); do
  podman pull --quiet "$image" >/dev/null
done

systemctl --user stop cloudflared.service mealie.service mealie-pod.service 2>/dev/null || true

if podman volume exists mealie-data; then
  mkdir -p "$backups"
  podman volume export mealie-data | gzip > "$backups/mealie-data-$(date +%Y%m%d-%H%M%S).tar.gz"
  ls -1t "$backups"/mealie-data-*.tar.gz | tail -n +8 | xargs -r rm --
fi

install -m 0644 "${units[@]/#/$src/}" "$dst/"
systemctl --user daemon-reload
systemctl --user start mealie.service cloudflared.service
systemctl --user is-active mealie.service cloudflared.service
