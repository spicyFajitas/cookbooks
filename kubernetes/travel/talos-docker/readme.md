# Talos in Docker

Single-node Talos cluster on your laptop: one control plane node that also runs workloads.
Use it to try the travel lab's Argo CD setup, or a Talos config, without touching the
Proxmox host.

## Prerequisites

- Docker 18.03 or newer, running.
- `kubectl`, `helm`.
- `talosctl`:

  ```shell
  brew install siderolabs/tap/talosctl   # needs: brew tap siderolabs/tap
  curl -sL https://talos.dev/install | sh   # Linux or WSL alternative
  ```

- Linux: if the cluster reports `Failed to check br_netfilter`, run `sudo modprobe br_netfilter`.
- macOS, if `docker.sock` can't be found:

  ```shell
  sudo ln -s "$HOME/.docker/run/docker.sock" /var/run/docker.sock
  ```

## Create the cluster

Write the kubeconfig to its own file so your other contexts are untouched:

```shell
export KUBECONFIG=~/.kube/talos-docker.yaml
talosctl cluster create docker \
  --name talos-docker \
  --workers 0 \
  --cpus-controlplanes 2.0 \
  --memory-controlplanes 6GiB \
  --config-patch '[{"op":"add","path":"/cluster/allowSchedulingOnControlPlanes","value":true}]' \
  --talosconfig-destination ~/.talos/talos-docker.yaml
```

Startup takes a minute or more. Check it:

```shell
kubectl get nodes -o wide
```

If `~/.kube/config` was modified instead of `~/.kube/talos-docker.yaml`, restore your
old file and write the kubeconfig explicitly:

```shell
talosctl --talosconfig ~/.talos/talos-docker.yaml kubeconfig ~/.kube/talos-docker.yaml
```

The context is named `admin@talos-docker`. Select it with `kubie ctx admin@talos-docker`.

## Talos commands

```shell
export TALOSCONFIG=~/.talos/talos-docker.yaml
talosctl config info
talosctl dashboard
```

`upgrade` and `reset` don't work in Docker. Recreate the cluster instead.

## Argo CD

Same steps as the travel lab, from the repo root:

```shell
helm install argocd argo-cd --repo https://argoproj.github.io/argo-helm --version 10.20.4 \
  -n argocd --create-namespace -f kubernetes/platform/argocd/values.yaml --wait
kubectl apply -f kubernetes/travel/root.yaml
```

Argo CD reads from `main`, so `kubernetes/travel/` must be merged first.

## Limits

- No default StorageClass. An app with a PVC needs a provisioner, such as
  local-path-provisioner, added as an app.
- No load balancer and no ingress controller. Use `kubectl port-forward`, or publish
  ports on creation with `-p 8080:80/tcp,8443:443/tcp`.
- On macOS, virtual IPs aren't supported.

## Destroy

```shell
talosctl cluster destroy --name talos-docker
rm ~/.kube/talos-docker.yaml ~/.talos/talos-docker.yaml
```
