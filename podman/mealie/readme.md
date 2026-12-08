# Mealie (DigitalOcean, Fedora CoreOS + Podman Quadlet)

<https://mealie.adfulton.com>, on a 1 vCPU / 1 GB droplet.

| Piece | Where |
| --- | --- |
| Droplet, CoreOS image, firewall (SSH only) | `terraform/digital_ocean/main.tf` |
| OS config: `apps` user, Zincati window, zram, `do-agent` metrics container (podman auto-update) | `terraform/digital_ocean/mealie.bu` (Butane, rendered by the `ct` provider) |
| Mealie + cloudflared pod | `podman/mealie/*.pod`, `*.container` (rootless Quadlet, user `apps`) |
| Deploys | `.github/workflows/mealie-deploy.yml` runs `deploy.sh` over SSH on every push to `main` touching `podman/mealie/` |
| Image updates | Renovate bumps `Image=` tags (custom regex manager); minor/patch auto-merge, then deploy |
| OS updates | Zincati: reboots into new CoreOS releases daily 01:00–06:00 Pacific. Renovate bumps `fcos_version` in `main.tf`, which only affects new droplets |

Traffic: Cloudflare → `mealie` tunnel (`e0638d00-…`, dedicated to Mealie, not the homelab
tunnel) → cloudflared sidecar → `http://localhost:9000` inside the pod. No inbound ports.

Each deploy pulls the new images, stops the pod, exports the `mealie-data` volume to
`~apps/backups/` (newest 7 kept), installs the units, and starts Mealie, waiting up to 10
minutes for its healthcheck (`Notify=healthy`). A deploy that changes nothing exits early.

## Build

1. **DigitalOcean API token**: create one (API → Tokens) and put it in
   `terraform/digital_ocean/credentials.auto.tfvars` as `do_api_token`.

2. **Deploy key**:

   ```bash
   ssh-keygen -t ed25519 -N "" -C mealie-deploy -f ~/.ssh/mealie-deploy
   echo "mealie_deploy_ssh_public_key = \"$(cat ~/.ssh/mealie-deploy.pub)\"" >> terraform/digital_ocean/credentials.auto.tfvars
   gh secret set MEALIE_DEPLOY_SSH_KEY < ~/.ssh/mealie-deploy
   ```

3. **Droplet**. The image upload can take ~15 minutes. Targeted so `web_application`
   (the old Docker droplet) isn't touched:

   ```bash
   cd terraform/digital_ocean
   terraform apply -target=digitalocean_droplet.mealie -target=digitalocean_firewall.mealie
   NEW=$(terraform output -raw mealie_ipv4)
   ```

4. **Host key and address for Actions** (compare the fingerprint with
   `ssh -i ~/.ssh/mealie-deploy core@$NEW ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub` before trusting it):

   ```bash
   ssh-keyscan -t ed25519 $NEW | gh secret set MEALIE_KNOWN_HOSTS
   gh variable set MEALIE_HOST --body $NEW
   ```

5. **Tunnel token**, copied from the old droplet's connector straight into a podman
   secret, without it touching disk or the terminal:

   ```bash
   OLD=45.55.224.52
   ssh root@$OLD "docker inspect mealie-cloudflare_tunnel_mealie-1 --format '{{range .Config.Env}}{{println .}}{{end}}' | sed -n 's/^TUNNEL_TOKEN=//p'" \
      | ssh -i ~/.ssh/mealie-deploy apps@$NEW 'podman secret create cloudflared-token -' 
   ```

## Cutover

Old Mealie is down from step 1 until step 4 (a few minutes).

1. Stop the old stack (Mealie and its tunnel connector) and pull its data:

   ```bash
   ssh root@$OLD 'cd /opt/mealie && docker compose down && tar -C /opt/mealie/data -czf - .' > ~/mealie-data.tgz
   ```

2. Load it into the new volume:

   ```bash
   ssh -i ~/.ssh/mealie-deploy apps@$NEW 'podman volume create mealie-data && podman volume import mealie-data -' < ~/mealie-data.tgz
   ssh -i ~/.ssh/mealie-deploy apps@$NEW 'podman unshare chown -R 1000:1000 "$(podman volume inspect mealie-data --format "{{.Mountpoint}}")"'
   ```

3. Cloudflare Zero Trust → Networks → Tunnels → `mealie` → Public Hostname
   `mealie.adfulton.com`: change the service from `http://10.108.0.2:9925` to
   `http://localhost:9000`.

4. Merge the PR. The push to `main` runs `mealie-deploy`. (If it's already merged,
   `gh workflow run mealie-deploy.yml`.)

5. Check: `curl -s -o /dev/null -w "%{http_code}\n" https://mealie.adfulton.com/` → `200`,
   then log in and spot-check recipes and images. Rollback: on the old droplet,
   `cd /opt/mealie && docker compose up -d` and set the tunnel route back.

6. After a few quiet days: remove `digitalocean_droplet.web_application` from `main.tf`
   and `terraform destroy -target=digitalocean_droplet.web_application`.

## Day to day

```bash
ssh -i ~/.ssh/mealie-deploy apps@$NEW systemctl --user status mealie cloudflared
ssh -i ~/.ssh/mealie-deploy apps@$NEW journalctl --user -u mealie -n 50
ssh -i ~/.ssh/mealie-deploy apps@$NEW podman stats --no-stream
ssh -i ~/.ssh/mealie-deploy core@$NEW rpm-ostree status          # OS version / pending update
ssh -i ~/.ssh/mealie-deploy apps@$NEW ls -lh backups/
```

Restore a backup: stop `mealie.service`, `podman volume import mealie-data <file>`, start it.

Accounts: `ALLOW_SIGNUP=false`, so add people with an invite link from the Mealie admin
page.

**Changing `mealie.bu`** only takes effect on a new droplet (Ignition runs once). To rebuild:
copy a backup off the box, `terraform apply -replace=digitalocean_droplet.mealie`, then redo
Build steps 4–5 and import the backup as in Cutover step 2. A new CoreOS version in `main.tf`
never needs a rebuild; Zincati keeps the running droplet current.
