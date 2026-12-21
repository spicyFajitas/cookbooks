# amber

Standalone single-node Talos Linux cluster at the parents' site (ThinkCentre
M93p), with its own Argo CD. Nothing depends on the homelab cluster or the
SD-WAN link, except k8up backups to the NAS.

## Install

Run from a machine on the parents' LAN. `_out/` holds cluster secrets and is
gitignored. Don't commit it.

1. Boot the node from a Talos metal ISO on USB. Check the disk name:

   ```sh
   talosctl get disks --insecure --nodes 192.168.0.2
   ```

2. Generate and apply the config, then bootstrap:

   ```sh
   talosctl gen config amber https://192.168.0.2:6443 --output-dir _out \
     --install-disk /dev/sda \
     --install-image ghcr.io/siderolabs/installer:v1.14.8 \
     --config-patch @kubernetes/amber/talos/patch.yaml
   talosctl apply-config --insecure --nodes 192.168.0.2 --file _out/controlplane.yaml
   export TALOSCONFIG=$PWD/_out/talosconfig
   talosctl config endpoint 192.168.0.2
   talosctl config node 192.168.0.2
   talosctl bootstrap
   talosctl kubeconfig _out/kubeconfig
   export KUBECONFIG=$PWD/_out/kubeconfig
   ```

3. Install Argo CD, then apply the root app:

   ```sh
   helm repo add argo https://argoproj.github.io/argo-helm
   helm install argocd argo/argo-cd --version 10.20.12 -n argocd --create-namespace \
     -f kubernetes/amber/platform/argocd/values.yaml
   kubectl apply -f kubernetes/amber/argocd-apps/root.yaml
   ```

The `talos/patch.yaml` gateway (`192.168.0.1`) and the zot registry mirrors
(containerd falls back to upstream until zot is running) must match the
parents' network.

## Layout

- `talos/`: machine config patch.
- `argocd-apps/`: root app, `apps` ApplicationSet (one Application per `apps/*`
  directory, namespace = directory name), Argo CD and local-path-provisioner.
- `apps/<app>/`: plain Kustomize, no shared base.
- `platform/`: values for cluster components.

## Access

Homepage `192.168.0.2:30801`, Speedtest Tracker `192.168.0.2:30802`, zot
`192.168.0.2:5000`. Keep these on trusted networks in UniFi. Paperless is
ClusterIP only until HTTPS is set up (port-forward `svc/paperless-ngx 8000`).

## Not set up yet

- SOPS operator and age key (`*.sops.yaml` still hold `CHANGEME` placeholders)
- k8up (the `schedule.yaml` files need its CRDs and global S3 secret)
- cert-manager and cloudflared for `spicylab.dev`
- Monitoring: blackbox-exporter runs, but nothing scrapes it
