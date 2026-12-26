# Talos Upgrades (tuppr)

Read upstream Talos Linux docs for Support Matrix and Supported Upgrade Paths

- <https://docs.siderolabs.com/talos/v1.15/getting-started/support-matrix>
- <https://docs.siderolabs.com/talos/v1.15/configure-your-talos-cluster/lifecycle-management/upgrading-talos#supported-upgrade-paths>

```shell
export SOPS_AGE_KEY_FILE="$HOME/.config/sops/age/amber.txt"
kubie ctx admin@amber
cd kubernetes/amber/topf
```

```sh
kubectl --context admin@amber get talosupgrade
talosctl --talosconfig _out/talosconfig version
```

Talos: edit `kubernetes/amber/platform/tuppr/talosupgrade.yaml` and merge. The node(s) will
reboot.

```shell
kubectl --context admin@amber get talosupgrade -w
```

Kubernetes: edit `kubernetes/amber/platform/tuppr/kubernetesupgrade.yaml` and merge. There's no
reboot.

```sh
kubectl --context admin@amber get kubernetesupgrade -w
kubectl --context admin@amber get nodes -o wide
```

Afterwards, set `talosVersion` and `kubernetesVersion` in `topf/topf.yaml` to
match, then check for drift. Don't bump `kubernetesVersion` alone and apply it:
that skips kube-proxy and checks nothing.

```sh
topf apply --dry-run
```

## Layout

- `talos/`: patches for the initial install.
- `topf/`: machine config for ongoing changes.
- `argocd-apps/`: root app, `apps` ApplicationSet (namespace = directory name)
  and platform Applications.
- `apps/<app>/`: plain Kustomize, no shared base.
- `platform/`: values and manifests for cluster components.
