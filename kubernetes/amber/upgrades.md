# Talos Upgrades (tuppr)

```shell
export SOPS_AGE_KEY_FILE="$HOME/.config/sops/age/amber.txt"
kubie ctx admin@amber
cd kubernetes/amber/topf
```

```sh
kubectl --context admin@amber get talosupgrade
talosctl --talosconfig _out/talosconfig version
```

Kubernetes: edit `platform/tuppr/kubernetesupgrade.yaml` and merge. There's no
reboot.

```shell
kubectl --context admin@amber get talosupgrade -w
```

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
