# AGENTS.md

Instructions for AI coding agents (Claude Code, Codex, Copilot, etc.) working in this repo.

## Hard rules

- **Never `git commit` or `git push`.** The maintainer commits and pushes everything themselves. Leave changes uncommitted in the working tree. This includes `git commit --amend`, `git push --force`, tagging, and opening PRs (`gh pr create`). Don't run `/ship`-style workflows. Staging (`git add`) is fine only if asked.
- **Never apply changes to live infrastructure.** Write the code/manifests only. No `kubectl apply`/`delete`/`edit`, `terraform apply`/`destroy`, `ansible-playbook` against real hosts, or changes made directly on source hosts. Kubernetes changes deploy via Argo CD after merge.
- **Never scale or resize infrastructure** (replicas, node counts, droplet sizes, PVCs) without explicit go-ahead, even mid-incident.
- **Never commit or print secrets.** Don't read, cat, or echo `ansible/vault-pass.txt`, `certs/*.key`, `.env` files, `*.tfvars`, `*tfstate*`, the SOPS age key (`~/.config/sops/age/keys.txt`), or decrypted SOPS output. Kubernetes secrets are `*.sops.yaml` files under `kubernetes/` and must be SOPS-encrypted (see `.sops.yaml`).
- **This repo is public.** Never add data exports, database dumps, backups or archives to it.
- **Always abstract identifying information out of the code.** Use a generic description or placeholder for places, people, addresses and similar details, in code, config, comments and docs. For example, write "parents house" instead of the town name.

## Repo layout

| Path | What's there |
|------|--------------|
| `ansible/` | Roles (`helper/*`, `k3s_*`, `proxmox`), inventory, `site.yml` |
| `kubernetes/apps/` | Per-app Kustomize dirs. Start new apps from `_template/` |
| `kubernetes/platform/` | Cluster platform: argocd, traefik, cert-manager, external-dns, cloudflared, monitoring, loki, k8up, sops-secrets-operator, image-updater |
| `kubernetes/argocd-apps/` | Argo CD `Application`/`ApplicationSet` definitions (app-of-apps via `root.yaml`) |
| `kubernetes/talos/` | Talos setup notes and patch. The homelab cluster is k3s |
| `terraform/` | `digital_ocean/`, `proxmox/` |
| `podman/` | Podman/quadlet services (e.g. `mealie/`) |
| `packer/` | VM image templates for Proxmox |
| `docs/`, `mkdocs.yml` | MkDocs site (deployed by `docs.yml` on pushes to main that touch `docs/` or `mkdocs.yml`) |
| `userscripts/` | Personal bash scripts |
| `.github/` | Workflows and Renovate config |

- `kubernetes/readme.md` predates Argo CD and SOPS, and `ansible/readme.md` describes roles and inventory files that aren't in the tree. Trust the code over both.
- A push to `main` touching `podman/mealie/` deploys to the live droplet (`mealie-deploy.yml`).
- Changes to `terraform/digital_ocean/mealie.bu` only take effect on a new droplet.

## Validation (safe to run locally)

- Pre-commit hooks: `pre-commit run --all-files`
- YAML lint: `yamllint .`
- Ansible (from `ansible/`): `ANSIBLE_VAULT_PASSWORD_FILE=vault-pass.txt ansible-lint`; `ansible-playbook --syntax-check` / `--check` only if asked
- Kubernetes: `kubectl kustomize kubernetes/apps/<app> | kubeconform -strict -summary -ignore-missing-schemas` (mirrors `kubernetes-validate.yml`)
- Terraform: `terraform fmt -check` and `terraform validate`; `terraform plan` only if asked

If a tool isn't installed, say the check was skipped.

## Conventions

- Keep manifest/config edits minimal: change the config, don't add explanatory comment blocks.
- Pin image tags and chart versions explicitly; Renovate handles bumps (`.github/renovate.json`).
- Renovate auto-merges minor, patch, pin and digest updates, so they deploy without review.
- One namespace per app, named after its directory. `kustomization.yaml` sets the namespace and the `app: <name>` label and selectors.
- Ingress: `ingressClassName: traefik`, annotation `cert-manager.io/cluster-issuer: letsencrypt-dns`, host `<name>.spicyfajitas.com`.
- PVCs omit `storageClassName`.
- Backups: a namespace with data worth keeping needs a `Schedule` in `kubernetes/platform/k8up/01-schedules.yaml`. Annotate rebuildable PVCs `k8up.io/backup: "false"`. Back up Postgres with a `k8up.io/backupcommand` pod annotation.

## Adding a new Kubernetes app

1. Copy `kubernetes/apps/_template/` to `kubernetes/apps/<name>/` and replace `APP_NAME` (see the template's `README.md`).
2. Set the image, ports, resources and hostname.
3. Add storage, secrets and backups as needed, and list new manifests in `kustomization.yaml`.
4. Validate (above).

`argocd-apps/apps-appset.yaml` creates the Application after merge. Sync is automated with no prune or self-heal, so removing a manifest from git doesn't delete the resource. A new platform component needs its own `argocd-apps/platform-<name>.yaml`.

## Secrets workflow

- Kubernetes app secrets (`SopsSecret`) live at the top level of the app's folder, e.g. `kubernetes/apps/<app>/03-<name>.sops.yaml`, not in a `secrets/` subfolder, and must be listed in the app's `kustomization.yaml` `resources:` so Argo CD applies them.

- New secret: write the `SopsSecret` with placeholder values, then `sops --encrypt --in-place <file>`. The maintainer sets real values with `sops <file>`. See `kubernetes/platform/sops-secrets-operator/readme.md`.
- `kubernetes/platform/k8up/secrets/k8up-global.sops.yaml` is applied by hand.
- Ansible secrets are vault files (`ansible/roles/*/vaults/production.yml`). The maintainer edits them with `ansible-vault`.

## Environment notes

- Cluster: k3s, control-plane node `k3s` (10.100.10.12). Proxmox is 10.100.10.10; the NAS (MinIO, backup target) is 10.100.10.15.
- Use `KUBECONFIG=~/.kube/k3s-homelab.yaml`; never overwrite `~/.kube/config`.
- GitHub-hosted CI has no LAN access.
- `*.spicyfajitas.com` routes through a Cloudflare Tunnel to Traefik, so assume a new Ingress is public. LAN-only hosts need their own record (see `kubernetes/platform/external-dns/readme.md`).
- Mealie runs on a DigitalOcean droplet at `mealie.adfulton.com`, not in the cluster (`podman/mealie/readme.md`).
