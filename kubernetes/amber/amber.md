# amber

Standalone single-node Talos cluster at the parents' site (ThinkCentre M93p)
with its own Argo CD. Only k8up backups to the NAS depend on the homelab.
Run commands from the repo root. Credentials live in the ignored `_out/`.

## Install

Boot the Talos v1.14.7 metal ISO, then find the install disk.

```sh
MAINTENANCE_IP=192.168.0.2
talosctl get disks --insecure --nodes "$MAINTENANCE_IP"
```

Generate and validate the config. Back up `_out/` first if it exists.

```sh
talosctl gen config amber https://192.168.0.2:6443 --output _out \
  --talos-version v1.14.7 \
  --install-disk /dev/sda \
  --config-patch @kubernetes/amber/talos/installer.yaml \
  --config-patch-control-plane @kubernetes/amber/talos/remove-defaults.yaml \
  --config-patch-control-plane @kubernetes/amber/talos/patch.yaml
talosctl validate --mode metal --strict --config _out/controlplane.yaml
```

Install Talos. This erases the disk.

```sh
talosctl apply-config --insecure --nodes "$MAINTENANCE_IP" --file _out/controlplane.yaml
```

After the reboot, bootstrap etcd once and fetch the kubeconfig.

```sh
export TALOSCONFIG="$PWD/_out/talosconfig"
talosctl config endpoint 192.168.0.2
talosctl config node 192.168.0.2
talosctl bootstrap
talosctl kubeconfig _out/kubeconfig
export KUBECONFIG="$PWD/_out/kubeconfig"
```

Give the SOPS operator Amber's age key.

```sh
kubectl apply -f kubernetes/k3s-homelab/platform/sops-secrets-operator/namespace.yaml
kubectl -n sops-secrets-operator create secret generic sops-age-key \
  --from-file=keys.txt="$HOME/.config/sops/age/amber.txt"
```

Install Argo CD and the root app.

```sh
helm repo add argo https://argoproj.github.io/argo-helm
helm install argocd argo/argo-cd --version 10.20.12 -n argocd --create-namespace \
  -f kubernetes/amber/platform/argocd/values.yaml
kubectl apply -f kubernetes/amber/argocd-apps/root.yaml
```

Once the operators sync, apply the K8up credentials by hand. K8up won't start
without them.

```sh
kubectl wait --for=condition=Established --timeout=180s crd/sopssecrets.isindir.github.com crd/schedules.k8up.io
kubectl apply -f kubernetes/amber/platform/k8up/secrets/k8up-global.sops.yaml
```

If the installer image pull failed, patch the config and re-apply it.

```sh
talosctl machineconfig patch _out/controlplane.yaml \
  --patch @kubernetes/amber/talos/installer.yaml --output _out/controlplane-fixed.yaml &&
mv _out/controlplane-fixed.yaml _out/controlplane.yaml
```

## Machine config (TOPF)

`topf/` holds the machine config as patches. Run from `kubernetes/amber/topf`.

Take over the existing credentials once, before running any other `topf`
command, which would generate a new bundle.

```sh
export SOPS_AGE_KEY_FILE="$HOME/.config/sops/age/amber.txt"
talosctl gen secrets --from-controlplane-config ../_out/controlplane.yaml -o secrets.yaml
sops encrypt --in-place secrets.yaml
```

Preview and apply config changes. `topf apply` doesn't upgrade Talos.

```sh
topf apply --dry-run
topf apply
```

Regenerate the talosconfig if it's missing or expired.

```sh
topf talosconfig > ../_out/talosconfig
```

## Upgrades (tuppr)

`platform/tuppr/` holds a `TalosUpgrade` and a `KubernetesUpgrade`. Merge
`argocd-apps/platform-tuppr.yaml` only after `topf apply` has enabled
`kubernetesTalosAPIAccess`, or every upgrade fails. Renovate PRs for these
versions don't automerge.

Talos: edit `platform/tuppr/talosupgrade.yaml` and merge. The single node
reboots, so apps are down for a few minutes.

```sh
kubectl --context admin@amber get talosupgrade -w
talosctl --talosconfig _out/talosconfig version
```

Kubernetes: edit `platform/tuppr/kubernetesupgrade.yaml` and merge. There's no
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

## Apps

| Application | HTTPS hostname | LAN NodePort |
| --- | --- | --- |
| Homepage | `home.spicylab.dev` | `192.168.0.2:30801` |
| Paperless | `paperless.spicylab.dev` | None |
| Speedtest Tracker | `speedtest.spicylab.dev` | `192.168.0.2:30802` |

Get the initial admin credentials from the encrypted files. Paperless uses
`PAPERLESS_ADMIN_USER` and `PAPERLESS_ADMIN_PASSWORD`. Speedtest Tracker uses
`ADMIN_EMAIL` and `ADMIN_PASSWORD`.

```sh
export SOPS_AGE_KEY_FILE="$HOME/.config/sops/age/amber.txt"
sops kubernetes/amber/apps/paperless-ngx/paperless-ngx.sops.yaml
sops kubernetes/amber/apps/speedtest-tracker/speedtest-tracker.sops.yaml
```

Keep NodePorts on trusted networks. Speedtest Tracker's dashboard is public
through the wildcard tunnel. Check that the first K8up backup of each namespace
ran.

## Certificates and Cloudflare Tunnel

Replace the encrypted `CHANGEME` values before merging. The cert-manager token
needs Zone DNS Edit and Zone Read on `spicylab.dev`. The tunnel token must be
for a dedicated Amber tunnel, not the homelab one.

```sh
sops kubernetes/amber/platform/cert-manager/cloudflare-api-token.sops.yaml
sops kubernetes/amber/platform/cloudflared/cloudflare-tunnel-token.sops.yaml
```

Check the issuers and the connector.

```sh
kubectl --context admin@amber get clusterissuers
kubectl --context admin@amber -n cloudflared rollout status deployment/cloudflared
```

### Wildcard routing

Set up Cloudflare Access for private hosts first. Any new Ingress host can
become public automatically.

1. Add a published route for `*.spicylab.dev` to
   `https://traefik.traefik.svc.cluster.local:443` on the Amber tunnel.
2. Enable Match SNI to Host. Leave Host Header and Origin Server Name blank, and
   No TLS Verify off.
3. Make sure a proxied `*` CNAME points to
   `b886d896-80d3-4d40-a64b-771042412787.cfargotunnel.com`.

```sh
kubectl --context admin@amber get certificates -A
curl -I https://home.spicylab.dev
```

### LAN-only Argo CD

ExternalDNS publishes a DNS-only record for `argocd.spicylab.dev` pointing to
`192.168.0.2`. Traefik's `lan` listener accepts HTTPS from `192.168.0.0/24`
only, and the tunnel has no Argo CD route. ExternalDNS never deletes records.

Check that the public path doesn't serve Argo CD.

```sh
dig +short @1.1.1.1 argocd.spicylab.dev A  # 192.168.0.2
curl -I --resolve "argocd.spicylab.dev:443:$(dig +short @1.1.1.1 home.spicylab.dev A | head -1)" https://argocd.spicylab.dev/
```

The cert-manager and ExternalDNS namespaces hold separate encrypted copies of the
same Cloudflare token. Update both when rotating it. The `traefik-lan`
Service uses `externalIPs`, which newer kube-proxy versions disable, so migrate
it before upgrading past that.

## Monitoring

`apps/monitoring/` runs Prometheus, kube-state-metrics and Grafana in Amber,
independent of the homelab. Prometheus scrapes blackbox-exporter probes of
external sites and the homelab control plane and NAS. Grafana alerts to
Discord and is LAN-only at `192.168.0.2:30803` (no Ingress, so the tunnel
can't expose it).

Set the webhook before merging.

```sh
export SOPS_AGE_KEY_FILE="$HOME/.config/sops/age/amber.txt"
sops kubernetes/amber/apps/monitoring/grafana-discord.sops.yaml
```
