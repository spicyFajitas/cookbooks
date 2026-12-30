# Homelab Codex worker

The worker runs Codex in `/home/dev/workspace` on `homelab-codex`.
The worker connects outbound. The app server listens on a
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
   using the account and workspace you use on your phone. Enter the device
   login code in the browser. This authenticates the pod.

   ```bash
   kubectl -n claude exec -it deploy/claude -- codex login --device-auth
   ```

3. Give the worker ten seconds to pick up the login and time to enroll.
   The entrypoint already runs the app server. In the pod shell, use
   `codex remote-control pair` to request a short-lived manual code from it.
   From your workstation, run the equivalent command below.

   ```bash
   kubectl -n claude exec -it deploy/claude -- codex remote-control pair
   ```

   The [CLI pairing command](https://learn.chatgpt.com/docs/cli/reference)
   is experimental. Try the displayed code on the phone's manual pairing
   screen. If the app requires a desktop code or QR, follow OpenAI's
   [mobile setup guide](https://learn.chatgpt.com/docs/remote-connections).
   Pair the phone with the ChatGPT desktop app on Mac or Windows. The
   desktop can open remote projects over SSH if it can reach an SSH server
   on the project host. This pod has an SSH client only.

## Pairing troubleshooting

- **`no complete local package`** — Bare `codex remote-control` starts a
  managed daemon. Older images copied only the binaries. Use the `pair`
  subcommand to contact the server the entrypoint already started.
- **Waiting for enrollment** — Check `codex login status` in the pod and
  retry `codex remote-control pair` after the server has enrolled.
- **Socket connection failed** — Check `kubectl -n claude logs deploy/claude`
  for the login prompt or an app-server startup error.

## Operations

- The entrypoint clones `cookbooks`, `calcguard` and `devops` under
  `/home/dev/workspace` when missing. Existing checkouts keep local edits.
  Run `git pull` when you want to update them.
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
