# AGENTS.md

Instructions for AI coding agents (Claude Code, Codex, Copilot, etc.) working in this repo.

## Hard rules

- **Never `git commit` or `git push`.** The maintainer commits and pushes everything themselves. Leave changes uncommitted in the working tree. This includes `git commit --amend`, `git push --force`, tagging, and opening PRs (`gh pr create`). Don't run `/ship`-style workflows. Staging (`git add`) is fine only if asked.
- **Never apply changes to live infrastructure.** Write the code/manifests only. No `kubectl apply`/`delete`/`edit`, `terraform apply`/`destroy`, `ansible-playbook` against real hosts, or changes made directly on source hosts. Kubernetes changes deploy via Argo CD after merge.
- **Never scale or resize infrastructure** (replicas, node counts, droplet sizes, PVCs) without explicit go-ahead, even mid-incident.
- **Never commit or print secrets.** Don't read, cat, or echo `ansible/vault-pass.txt`, `certs/*.key`, `.env` files, or decrypted SOPS output. Kubernetes secrets are `*.sops.yaml` files under `kubernetes/` and must be SOPS-encrypted (see `.sops.yaml`).

## Repo layout

| Path | What's there |
|------|--------------|
| `ansible/` | Roles (`docker_host`, `k3s_*`, `proxmox`, `minecraft-*`, …), inventory, `site.yml` |
| `kubernetes/apps/` | Per-app Kustomize dirs. Start new apps from `_template/` |
| `kubernetes/platform/` | Cluster platform: argocd, traefik, cert-manager, external-dns, cloudflared, monitoring, loki, k8up, sops-secrets-operator, image-updater |
| `kubernetes/argocd-apps/` | Argo CD `Application`/`ApplicationSet` definitions (app-of-apps via `root.yaml`) |
| `kubernetes/talos/` | Talos cluster config |
| `terraform/` | `digital_ocean/`, `proxmox/` |
| `podman/` | Podman/quadlet services (e.g. `mealie/`) |
| `packer/` | VM image templates for Proxmox |
| `docs/`, `mkdocs.yml` | MkDocs site (deployed by `ci.yml` on pushes to main that touch `docs/` or `mkdocs.yml`) |
| `userscripts/` | Personal bash scripts |
| `.github/` | Workflows and Renovate config |

<!-- TODO: fill in anything non-obvious about each area -->

## Validation (safe to run locally)

<!-- TODO: confirm/adjust these commands -->
- Pre-commit hooks: `pre-commit run --all-files`
- YAML lint: `yamllint .`
- Ansible: `ansible-lint` (from `ansible/`), `ansible-playbook --syntax-check` / `--check` only if asked
- Kubernetes: `kustomize build kubernetes/apps/<app> | kubeconform -ignore-missing-schemas` (mirrors `kubernetes-validate.yml`)
- Terraform: `terraform fmt -check` and `terraform validate`; `terraform plan` only if asked

## Conventions

- Keep manifest/config edits minimal: change the config, don't add explanatory comment blocks.
- Pin image tags and chart versions explicitly; Renovate handles bumps (`.github/renovate.json`).
<!-- TODO: naming conventions, namespace per app?, labels, ingress/hostname patterns, storage classes, backup (k8up) expectations -->

## Adding a new Kubernetes app

<!-- TODO: steps, e.g.
1. Copy `kubernetes/apps/_template/` to `kubernetes/apps/<name>/`
2. ...
3. Picked up automatically by `argocd-apps/apps-appset.yaml`? -->

## Secrets workflow

- Kubernetes app secrets (`SopsSecret`) live at the top level of the app's folder, e.g. `kubernetes/apps/<app>/03-<name>.sops.yaml`, not in a `secrets/` subfolder, and must be listed in the app's `kustomization.yaml` `resources:` so Argo CD applies them.

<!-- TODO: how to create/edit a SOPS secret, where the age key lives (see kubernetes/platform/sops-secrets-operator/readme.md), Ansible vault usage -->

## Environment notes

<!-- TODO: cluster names, network/LAN constraints (CI has no LAN access), hosts, DNS/domains agents should know about -->
