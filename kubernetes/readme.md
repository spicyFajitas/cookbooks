# Kubernetes

## Overview

The homelab cluster is k3s, single control-plane node (`k3s`,
10.100.10.12, installed via `ansible/roles/k3s_server` -- see
`.claude-plan.md` for the full topology and buildout plan).

Keep one kubeconfig file per cluster in `~/.kube/`. Don't merge them.

```shell
mkdir -p ~/.kube
ssh root@10.100.10.12 "cat /etc/rancher/k3s/k3s.yaml" \
  | sed 's/127.0.0.1/10.100.10.12/; s/: default$/: k3s-homelab/' > ~/.kube/k3s-homelab.yaml
chmod 600 ~/.kube/k3s-homelab.yaml
```

Travel lab clusters: [`travel/readme.md`](travel/readme.md).
Talos in Docker on a laptop: [`travel/talos-docker/readme.md`](travel/talos-docker/readme.md).

## Switch from kubectx to kubie

[kubie](https://github.com/kubie-org/kubie) opens a shell per context, so switching in
one terminal doesn't affect the others.

1. Install, and remove kubectx:

   ```shell
   brew install kubie       # macOS
   cargo install kubie      # Linux (needs Rust), or use a release binary
   brew uninstall kubectx   # or: sudo apt remove kubectx
   ```

2. If `~/.kube/config` holds several contexts, export each to its own file:

   ```shell
   (umask 077; kubectl config view --minify --flatten --context=<name> > ~/.kube/<name>.yaml)
   ```

   Then move the old file aside so contexts aren't listed twice:

   ```shell
   mv ~/.kube/config ~/.kube/config.bak
   ```

3. Add completion to `~/.bashrc` or `~/.zshrc`:

   ```shell
   source <(kubie generate-completion)
   ```

Usage: `kubie ctx` picks a context, `kubie ns` picks a namespace, `exit` leaves.
Context names must be unique across files.

## Layout

```text
kubernetes/
  platform/           # cluster-wide infra, installed once, apps depend on it
    cert-manager/
    external-dns/
    cloudflared/
  apps/               # actual workloads
    magic/
```

No Helm/ArgoCD-managed GitOps yet (that's `.claude-plan.md` step 9) --
until then, this directory is the source of truth in the sense that "what's
in git is what you'd run to reproduce the cluster from scratch," not in the
sense that it's continuously reconciled. Each component's own `readme.md`
has the exact apply commands; run them in the order the top-level
`readme.md`/`.claude-plan.md` install order lists (platform pieces before
the apps that depend on them). Every component that installs via Helm
checks in a pinned chart version + `values.yaml` instead of ad hoc `--set`
flags, specifically so the installed config isn't tribal knowledge.

Anything genuinely secret (API tokens, tunnel credentials) is deliberately
**not** in git yet -- no Sealed Secrets/SOPS in place (`.claude-plan.md`'s
"No secrets management" gap). Each component's readme says what Secret it
needs and how to create it by hand in the meantime.
