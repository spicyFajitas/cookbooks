# Homelab Codex worker

Open ChatGPT Remote on your phone to work in `/home/dev/workspace` on
`homelab-codex`. The worker connects outbound. The app server listens on a
local Unix socket, so the pod needs no Service, Ingress or tunnel.

The app directory, namespace, Deployment and image package keep the name
`claude` so Argo CD updates the existing worker in place. The `claude-home`
PVC keeps the checkouts, Git config, SSH keys and Codex login across restarts.
The old Claude installation and login may still be on that volume.

## Connect the existing worker

1. After merge, wait for [the image build](../../../../.github/workflows/claude-image.yml)
   and Argo CD to roll out the Codex image. A pod using an older image can
   fail with `codex: command not found` until Image Updater picks up the
   build. Check the logs for the Codex version and login prompt.

   ```bash
   kubectl -n claude logs deploy/claude
   ```

2. [Sign in with ChatGPT](https://developers.openai.com/codex/auth/)
   using the account and workspace you use on your phone. Follow the link and
   enter the code in your browser.

   ```bash
   kubectl -n claude exec -it deploy/claude -- codex login --device-auth
   ```

3. Give the worker ten seconds to pick up the login and time to enroll. Open
   [Remote in ChatGPT](https://developers.openai.com/codex/remote) and select
   `homelab-codex`. If prompted to pair manually, generate a short-lived code
   in your terminal and enter it on the phone.

   ```bash
   kubectl -n claude exec -it deploy/claude -- codex remote-control pair
   ```

4. Choose a project under `/home/dev/workspace`. The entrypoint clones
   `cookbooks`, `calcguard` and `devops` when missing. Existing checkouts
   keep local edits. Run `git pull` when you want to update them.

## Operations

- Check the running app server with
  `kubectl -n claude exec deploy/claude -- codex app-server daemon version`.
- Open a shell with `kubectl -n claude exec -it deploy/claude -- bash`.
- [The image](image/Dockerfile) pins Codex alongside the homelab tools.
  The workflow publishes `ghcr.io/spicyfajitas/claude:codex` for the initial
  pull and [Image Updater](../../platform/image-updater/claude.yaml) tracks
  `1.0.<run number>` builds. Rollouts interrupt active work.
- The [service account](rbac.yaml) has cluster-wide read access through
  `view` and `claude-read`. The pod uses the mounted token for kubectl.

## Fresh install

For a new home, set up the SSH keys before deployment, then follow the
login and pairing steps above.

1. Generate dedicated keys for this pod (don't reuse your laptop's):

   ```bash
   ssh-keygen -t ed25519 -N '' -C homelab-codex -f /tmp/id_personal
   ssh-keygen -t ed25519 -N '' -C homelab-codex -f /tmp/id_work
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

2. Make sure the cluster can pull the GHCR package. For a new public
   package, set its visibility in GitHub Packages after the first build.

3. Set the Git identity in the pod shell. Replace the example addresses.

   ```bash
   git config --global user.name spicyFajitas
   git config --global user.email personal@example.com
   git -C ~/workspace/devops config user.email work@example.com
   ```
