# claude

Always-on Claude Code box, reachable from the Claude mobile app or
claude.ai/code through Remote Control. The pod only makes outbound
connections, so it has no Service, Ingress or tunnel route.

The container runs `claude remote-control` in `~/workspace`

## What lives where

- **Image** (`image/`, built to `ghcr.io/spicyfajitas/claude` by
  `.github/workflows/claude-image.yml`): OS packages plus kubectl,
  kubeconform, sops, helm, terraform, ansible-core, ansible-lint, yamllint and
  pre-commit. Renovate bumps the pinned versions. Every build is tagged
  `1.0.<run number>`, and Image Updater
  (`kubernetes/k3s-homelab/platform/image-updater/claude.yaml`) rolls the pod onto the
  newest tag, so the tag in `deployment.yaml` is only the starting point.
  A rollout recreates the pod, which ends any open session. The workflow posts
  the tag and commit subject to Discord using the `DISCORD_WEBHOOK_URL` GitHub
  Actions secret.
- **PVC** (`claude-home`, mounted as `/home/dev`): Claude Code itself
  (native install, self-updating), its login, the cloned repos, and git
  config. k8up backs it up like every other PVC.
- **ConfigMap** (`config/`): entrypoint, SSH config, GitHub host key.
- **Secret** (`claude-ssh.sops.yaml`): `id_personal` and `id_work`
  SSH private keys.

The pod runs as the `claude` ServiceAccount (`rbac.yaml`), which has
read-only cluster access: the built-in `view` role plus `claude-read` for
nodes, PVs, CRDs, RBAC and the platform CRDs (Argo CD, cert-manager, Traefik,
k8up, …). It can't read Secrets, exec into pods or change anything. `kubectl`
inside the pod uses the mounted token automatically, so no kubeconfig file is
needed.

## First-time setup

1. Generate dedicated keys for this pod (don't reuse your laptop's):

   ```bash
   ssh-keygen -t ed25519 -N '' -C claude-homelab -f /tmp/id_personal
   ssh-keygen -t ed25519 -N '' -C claude-homelab -f /tmp/id_work
   ```

   Add `id_personal.pub` to the spicyFajitas GitHub account and
   `id_work.pub` to the work account, then put the private keys into the
   secret, replacing both `REPLACE_ME` values:

   ```bash
   sops kubernetes/k3s-homelab/apps/claude/claude-ssh.sops.yaml
   ```

   Keys are multi-line, so use a YAML block scalar:

   ```yaml
   id_personal: |
     -----BEGIN OPENSSH PRIVATE KEY-----
     ...
     -----END OPENSSH PRIVATE KEY-----
   ```

2. Merge. The image workflow pushes `ghcr.io/spicyfajitas/claude:1.0.1`
   (its first run). The first time it runs, make the
   package public (GitHub → Packages → claude → Settings); the image holds no
   secrets. Argo CD retries the pull until the image exists.

3. Log in once. Remote Control needs a claude.ai subscription login:

   ```bash
   kubectl -n claude exec -it deploy/claude -- bash -lc 'claude auth login'
   ```

   Open the URL it prints. Within 30s the entrypoint loop restarts
   `claude remote-control`, which then stops at a workspace trust prompt.
   Attach and accept it (press Enter if the screen is blank; detach with
   `Ctrl-p Ctrl-q`, not `Ctrl-c`):

   ```bash
   kubectl -n claude attach -it deploy/claude
   ```

   Both answers are saved on the PVC, so restarts don't ask again.
   The entrypoint loop retries `claude remote-control` every 30s and picks the
   login up without a restart.

4. Set the git identity (it persists on the PVC):

   ```bash
   kubectl -n claude exec -it deploy/claude -- bash -lc '
     git config --global user.name spicyFajitas
     git config --global user.email <personal email>
     git -C ~/workspace/devops config user.email <work email>'
   ```

5. Open the Claude app → Code. The session shows up as `homelab-claude`.

## Day to day

- **Logs / Remote Control status:**
  `kubectl -n claude attach -it deploy/claude` (detach with `Ctrl-p Ctrl-q`)
- **Shell:** `kubectl -n claude exec -it deploy/claude -- bash`
- **New tool:** add it to `image/Dockerfile` and merge; the new build rolls
  out on its own. Anything installed by hand outside `/home/dev` is lost
  when the pod restarts.
- **Add a repo:** add a `clone` line to `config/entrypoint.sh`, or just
  `git clone` into `~/workspace` (it persists).
- **Repos aren't auto-pulled.** Ask Claude to `git pull`, or run it yourself.
