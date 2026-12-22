# amber

Standalone single-node Talos Linux cluster at the parents' site (ThinkCentre
M93p), with its own Argo CD. Nothing depends on the homelab cluster or the
SD-WAN link, except k8up backups to the NAS.

## Install

Run from the repository root on the parents' LAN. Keep generated credentials
in the ignored `_out/` directory. Check that the gateway in `talos/patch.yaml`
matches the LAN (`192.168.0.1`).

1. Boot the Talos v1.14.7 metal ISO. Set `MAINTENANCE_IP` to the address on
   the console. Confirm the install disk before continuing.

   ```sh
   MAINTENANCE_IP=192.168.0.2
   talosctl version --client
   talosctl get disks --insecure --nodes "$MAINTENANCE_IP"
   ```

1. For a fresh install, generate credentials and validate the config. The installer patch pins the stock Image Factory metal image to
   v1.14.7. The two control-plane patches replace the generated hostname, taints and kubelet settings
   in order. If the first apply was rejected and `_out/` still exists,
   preserve it with `mv _out "_out-backup-$(date +%s)"` first. For an
   existing cluster, retain its credentials and skip fresh generation.

   ```sh
   talosctl gen config amber https://192.168.0.2:6443 --output _out \
     --talos-version v1.14.7 \
     --install-disk /dev/sda \
     --config-patch @kubernetes/amber/talos/installer.yaml \
     --config-patch-control-plane @kubernetes/amber/talos/remove-defaults.yaml \
     --config-patch-control-plane @kubernetes/amber/talos/patch.yaml
   talosctl validate --mode metal --strict --config _out/controlplane.yaml
   ```

1. After validation passes, apply the config to the maintenance address.
   This installs Talos on the selected disk and erases its contents.

   ```sh
   talosctl apply-config --insecure --nodes "$MAINTENANCE_IP" --file _out/controlplane.yaml
   ```

1. Wait for the node to reboot from disk at `192.168.0.2`. Confirm the
   server reports v1.14.7 before bootstrapping etcd once.

   ```sh
   export TALOSCONFIG="$PWD/_out/talosconfig"
   talosctl config endpoint 192.168.0.2
   talosctl config node 192.168.0.2
   talosctl version
   ```

   ```sh
   talosctl bootstrap
   talosctl kubeconfig _out/kubeconfig
   export KUBECONFIG="$PWD/_out/kubeconfig"
   ```

1. Confirm that `KUBECONFIG` points to Amber. Bootstrap the operator with
   Amber's age key before installing Argo CD.

   ```sh
   kubectl config current-context
   kubectl apply -f kubernetes/k3s-homelab/platform/sops-secrets-operator/namespace.yaml
   kubectl -n sops-secrets-operator create secret generic sops-age-key \
     --from-file=keys.txt="$HOME/.config/sops/age/amber.txt"
   ```

1. Install Argo CD, then apply the root app after the manifests reach main:

   ```sh
   helm repo add argo https://argoproj.github.io/argo-helm
   helm install argocd argo/argo-cd --version 10.20.12 -n argocd --create-namespace \
     -f kubernetes/amber/platform/argocd/values.yaml
   kubectl apply -f kubernetes/amber/argocd-apps/root.yaml
   ```

1. Argo CD installs the SOPS and K8up operators using the shared platform
   values. Once the operator Applications have synced, bootstrap the global
   backup credentials by hand. K8up needs this Secret to start.

   ```sh
   kubectl wait --for=condition=Established --timeout=180s crd/sopssecrets.isindir.github.com crd/schedules.k8up.io
   kubectl apply -f kubernetes/amber/platform/k8up/secrets/k8up-global.sops.yaml
   kubectl -n k8up wait --for=create secret/k8up-global --timeout=180s
   kubectl -n k8up get pods
   kubectl get storageclass
   ```

## Retry a failed installer pull

If the initial install failed pulling `ghcr.io/siderolabs/installer`, keep
the existing credentials. Talos 1.14 uses Image Factory. Patch the local
config and validate it before replacing the original.

```sh
talosctl machineconfig patch _out/controlplane.yaml \
  --patch @kubernetes/amber/talos/installer.yaml \
  --output _out/controlplane-fixed.yaml &&
talosctl validate --mode metal --strict --config _out/controlplane-fixed.yaml &&
mv _out/controlplane-fixed.yaml _out/controlplane.yaml
```

If the console still shows maintenance mode, repeat the install step using
the current maintenance IP. If the node already accepted the config and
requires authentication, use the original client credentials instead.

```sh
export TALOSCONFIG="$PWD/_out/talosconfig"
talosctl apply-config --endpoints 192.168.0.2 --nodes 192.168.0.2 --file _out/controlplane.yaml
```

Continue with bootstrap only after installation and reboot succeed.

## Paperless and Speedtest Tracker

The apps ApplicationSet includes both apps. For a fresh installation,
open the encrypted files locally to retrieve the initial admin credentials.
Paperless uses `PAPERLESS_ADMIN_USER` and `PAPERLESS_ADMIN_PASSWORD`.
Speedtest Tracker uses `ADMIN_EMAIL` and `ADMIN_PASSWORD`.

```sh
export SOPS_AGE_KEY_FILE="$HOME/.config/sops/age/amber.txt"
sops kubernetes/amber/apps/paperless-ngx/paperless-ngx.sops.yaml
sops kubernetes/amber/apps/speedtest-tracker/speedtest-tracker.sops.yaml
```

Keep the database passwords and application keys for restores. Verify
the first K8up backup for each namespace after sync. Speedtest Tracker
allows public dashboard access through the wildcard tunnel.

## Machine config with TOPF

`topf/` holds the machine config as small patches. `topf render` should match
the running node, apart from the Talos API access for tuppr and
`auto: "off"` on the hostname. Run from `kubernetes/amber/topf`. Talos
credentials stay out of git unless SOPS-encrypted.

1. Take over the existing credentials. Run this once, with `SOPS_AGE_KEY_FILE`
   set to the Amber key. `.sops.yaml` here encrypts `secrets.yaml`.

   ```sh
   export TALOSCONFIG="$PWD/../_out/talosconfig"
   talosctl -n 192.168.0.2 get machineconfig -o jsonpath='{.spec}' > /tmp/controlplane.yaml
   talosctl gen secrets --from-controlplane-config /tmp/controlplane.yaml -o secrets.yaml
   rm /tmp/controlplane.yaml
   sops encrypt --in-place secrets.yaml
   ```

1. Review, then apply. `--dry-run` shows the diff and changes nothing.

   ```sh
   topf render
   topf apply --dry-run
   topf apply
   ```

Keep `talosVersion` and `kubernetesVersion` in `topf.yaml` equal to what the
node runs. tuppr does the upgrades, so bump them after each one. `topf apply`
does not upgrade Talos.

## Automated upgrades with tuppr

`platform/tuppr/` holds a `TalosUpgrade` and a `KubernetesUpgrade`. Argo CD
installs the controller into `system-upgrade`. The upgrade resources are
cluster-scoped, so they use no namespace. tuppr runs one upgrade at a time and
reboots the single node. Apps are down until it returns.

Order matters. The controller authenticates to the Talos API through
`machine.features.kubernetesTalosAPIAccess`, which is in
`topf/all/05-tuppr-api-access.yaml`. Apply the TOPF config before merging
`argocd-apps/platform-tuppr.yaml`. Without it, the chart cannot create its
Talos `ServiceAccount` and every upgrade fails at the node.

Upgrading means editing the version in `platform/tuppr/` and merging.
tuppr does not enforce Talos's one-minor-at-a-time path, though the
admission webhook rejects unsupported jumps. Renovate opens PRs for both
versions without automerge, so each upgrade needs a manual merge.

```sh
kubectl --context admin@amber -n system-upgrade get pods
kubectl --context admin@amber get talosupgrade,kubernetesupgrade -w
talosctl --talosconfig _out/talosconfig version
```

## Layout

- `talos/`: machine config patches used by the initial install above.
- `topf/`: [TOPF](https://postfinance.github.io/topf/) cluster config for ongoing
  machine config changes.
- `argocd-apps/`: root app, `apps` ApplicationSet (one Application per `apps/*`
  directory, namespace = directory name), Argo CD and local-path-provisioner.
- `apps/<app>/`: plain Kustomize, no shared base.
- `platform/`: values for cluster components.

## Access

| Application | HTTPS hostname | LAN NodePort |
| --- | --- | --- |
| Homepage | `home.spicylab.dev` | `192.168.0.2:30801` |
| Paperless | `paperless.spicylab.dev` | None |
| Speedtest Tracker | `speedtest.spicylab.dev` | `192.168.0.2:30802` |

Keep NodePorts on trusted networks in UniFi. Speedtest Tracker generates
links and assets using its HTTPS hostname. Homepage links to both apps and
checks their Services internally. They may appear offline during initial sync.

### LAN-only Argo CD

ExternalDNS publishes a DNS-only Cloudflare A record for
`argocd.spicylab.dev` pointing to `192.168.0.2`. This exact record takes
precedence over the tunnel wildcard. Anyone can resolve the private
address. The tunnel's `websecure` listener has no Argo CD route.

ExternalDNS watches only opted-in DNSEndpoints in `external-dns`.
Its upsert-only policy leaves records in Cloudflare after their manifests
are removed. The two namespaces use separately encrypted copies of the
same Cloudflare API token. When rotating the token, update both files.

- `platform/cert-manager/cloudflare-api-token.sops.yaml`
- `platform/external-dns/cloudflare-api-token.sops.yaml`

Traefik's separate `lan` listener accepts HTTPS from `192.168.0.0/24`.
The `traefik-lan` Service uses the node's existing IP via
[`externalIPs`](https://kubernetes.io/blog/2026/05/14/kubernetes-v1-36-deprecation-and-removal-of-service-externalips/).
Migrate this Service before upgrading to a kube-proxy version that disables
that field.

After sync and certificate issuance, verify the LAN login page and check
that the public path does not serve Argo CD.

```sh
dig +short @1.1.1.1 argocd.spicylab.dev A  # 192.168.0.2
curl -I https://argocd.spicylab.dev/
curl -I --resolve "argocd.spicylab.dev:443:$(dig +short @1.1.1.1 home.spicylab.dev A | head -1)" https://argocd.spicylab.dev/
```

## Certificates and Cloudflare Tunnel

Before merging, replace both encrypted `CHANGEME` values from the repo root.
Argo CD syncs these files automatically.

```sh
export SOPS_AGE_KEY_FILE="$HOME/.config/sops/age/amber.txt"
sops kubernetes/amber/platform/cert-manager/cloudflare-api-token.sops.yaml
sops kubernetes/amber/platform/cloudflared/cloudflare-tunnel-token.sops.yaml
```

- Set `api-token` to a Cloudflare API token scoped to `spicylab.dev` with
  Zone DNS Edit and Zone Read. Use `letsencrypt-dns-staging` for DNS-01
  testing and `letsencrypt-dns` for trusted certificates.
- Set `token` to the connector token for a dedicated, remotely managed
  Amber tunnel. Reusing the homelab tunnel would split traffic between clusters.

After sync, check both issuers and confirm the Amber connector is healthy
in Cloudflare. Issuer readiness alone does not test DNS permissions.

```sh
kubectl --context admin@amber get clusterissuers
kubectl --context admin@amber -n cloudflared rollout status deployment/cloudflared
```

### Wildcard routing

Configure Cloudflare Access for private hosts before enabling the wildcard.
Homepage has no login. New matching Ingress hosts can become public automatically.

1. On the Amber tunnel, add one published application route for
   `*.spicylab.dev` to `https://traefik.traefik.svc.cluster.local:443`.
2. Enable [Match SNI to Host](https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/configure-tunnels/origin-parameters/#matchsnitohost).
   Leave HTTP Host Header and Origin Server Name blank. Keep No TLS Verify
   off so Traefik presents a verified certificate for each requested host.
3. In Cloudflare DNS, ensure a proxied CNAME named `*` in `spicylab.dev`
   points to `b886d896-80d3-4d40-a64b-771042412787.cfargotunnel.com`.
   Leave the apex record unchanged.

For each app, keep its own HTTPS Ingress and cert-manager certificate.
Check readiness and test the public route with:

```sh
kubectl --context admin@amber get certificates -A
dig +short home.spicylab.dev
curl -I https://home.spicylab.dev
```

## Not set up yet

- Monitoring: blackbox-exporter runs, but nothing scrapes it
