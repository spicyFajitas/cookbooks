# Stretched cluster: homelab (`k3s`) + parents' site (`amber`)

One k3s cluster, two sites. `amber` is a wired agent with taint
`site=parents:NoSchedule` and zone label `topology.kubernetes.io/zone=parents`.
The overlays and Ansible inventory expect its wired address (`eno1`) to be
`192.168.0.2` on the parents' default network, routed over UniFi SD-WAN.

## Layout

```text
kubernetes/
  base/<app>/                 site-neutral manifests, no namespace, no hostnames
  overlays/
    k3s/<app>/                homelab: namespace, ingress, legacy names
    amber/<app>/              parents' site: namespace, nodeSelector, toleration, NodePort
  apps/<app>/                 NOT YET MIGRATED (still the old flat layout)
  platform/                   cluster-wide components (unchanged)
```

- An overlay is the unit Argo CD deploys. The existing `apps` ApplicationSet
  watches both `apps/*` and `overlays/k3s/*`. Move each app's entry point in
  one change so the set generates exactly one Application per name and keeps
  ownership of it. `apps-amber` watches `overlays/amber/*` and names each
  Application and namespace `<app>-amber`.
- Images are pinned in `base/` only, so Renovate bumps both sites with one PR.
- To put an app on amber, add `overlays/amber/<app>/` with `namespace:`, the
  amber node selector/toleration patch, and any site secrets. Nothing else.
- Overlays never hardcode the namespace inside base manifests. Base files must
  not contain `metadata.namespace`.
- Secrets: `*.sops.yaml` sit at the top of the overlay and are listed in its
  `kustomization.yaml`. Replace the encrypted `CHANGEME` placeholders with
  unique credentials using `sops <file>` before merging. Argo CD syncs them
  automatically.

## What was changed on this branch

| Area | Change |
| --- | --- |
| `base/zot`, `overlays/{k3s,amber}/zot` | k3s overlay keeps `zot-homelab` names and the `site: homelab` Deployment selector. The Service selector also pins `site: homelab`. Amber requests 10Gi and uses seven-day retention; monitor filesystem usage because neither is a hard disk quota. |
| `base/speedtest-tracker`, overlays | k3s output is byte-identical to the old manifests. amber: separate namespace, NodePort 30802, no pinned speedtest server |
| `base/paperless-ngx`, amber overlay | Paperless, Postgres and Valkey. ClusterIP for initial testing via port-forward; private HTTPS needed for family access. |
| `base/family-homepage`, amber overlay | Parent-facing dashboard, NodePort 30801. Edit `overlays/amber/family-homepage/*.yaml` |
| `base/blackbox-exporter`, amber overlay | Probes from amber. Prometheus scrape jobs `blackbox-amber-http/tcp`; Grafana rule `amber-probe-failing` -> Discord |
| `platform/k8up/schedules.yaml` | Schedules for the two amber namespaces. `PodConfig` named `amber` gives backup pods the toleration |
| `ansible/` | `amber` in the `k3s_agent` inventory group, registry mirror play |
| CI / Renovate | CI renders every overlay; Renovate scans `kubernetes/base` |

## Access

Homepage and Speedtest Tracker use NodePorts `30801` and `30802` on amber
with `externalTrafficPolicy: Local`. Keep those ports and zot's port `5000`
on trusted networks in UniFi. Cluster traffic (including monitoring and
backups) crosses SD-WAN. Paperless stays on a ClusterIP until private HTTPS
is configured; then add its URL to Homepage.

## Migration plan

Prepare the branch and fill the encrypted placeholders before merging. Argo
CD deploys from `main` after merge.

### 1. Docs (done)
`docs/src/parents/home access points.md` and `docs/src/homelab/hardware
inventory.md` corrected.

### 2. Verify the wired agent

SSH to `adam@192.168.0.2` works over Ethernet (`eno1`). Set the wired profile
to `192.168.0.2/24` in `nmtui`. Amber's Wi-Fi (`wlp2s0`) can also join the
`10.100.20.0/24` VLAN, so keep it off the default route or disconnect it.
Two active interfaces on different subnets make k3s pick the wrong node IP.
If a different LAN or address is intentional, update
`ansible/inventory/host_vars/amber.yml` and the amber UI URLs together.

Pin the agent to the wired interface in `/etc/rancher/k3s/config.yaml` (the
file must be named `config.yaml`), then restart it:

```yaml
node-ip: 192.168.0.2
flannel-iface: eno1
```

```sh
sudo systemctl restart k3s-agent
```

From amber's local console, check the address and route:

```sh
ip -br addr
ip route get 10.100.10.12
systemctl is-active k3s-agent
sudo journalctl -u k3s-agent -n 50 --no-pager
```

The route to the control plane should leave through `eno1` with
`src 192.168.0.2`. Verify UniFi SD-WAN can route between both sites and that
amber can reach `10.100.10.12:6443`. SD-WAN must also allow UDP 8472 (Flannel
VXLAN) both ways between the nodes, and TCP 10250 from the control plane to
amber. If pods on amber cannot resolve service names, Flannel is not
reaching CoreDNS on the control plane. Check `node-ip`,
`flannel-iface` and those ports. Do not edit the Node object with
`kubectl edit`: the agent overwrites it. From the homelab context, confirm
`kubectl get node amber -o wide` reports `Ready` and `192.168.0.2`.

### 3. Protect existing workloads before moving paths

1. Deploy the controller policy and both ApplicationSet safeguards **before**
   moving any directories. Check the running controller for `--policy=create-update`
   and both sets for `preserveResourcesOnDeletion: true`. The controller will
   leave obsolete Applications in place for manual review. Disabling automated
   pruning alone does not prevent ApplicationSet deletion. Existing Applications
   may still have deletion finalizers; never delete them to force a refresh.

   ```sh
   kubectl -n argocd get pods -l app.kubernetes.io/name=argocd-applicationset-controller \
     -o custom-columns='POD:.metadata.name,READY:.status.containerStatuses[*].ready,ARGS:.spec.containers[*].args'
   kubectl -n argocd get applicationsets -o custom-columns='SET:.metadata.name,PRESERVE:.spec.syncPolicy.preserveResourcesOnDeletion'
   ```

   Verify a restorable backup. Record the Application UID, namespace UID, PVC
   UIDs and bound PV names before and after each move. Keep the same generator,
   basename, namespace and claim names. Stop if any UID or volume changes.
   A new claim with the same name can bind to an empty volume.

   ```sh
   app=speedtest-tracker
   kubectl -n argocd get applications.argoproj.io "$app" -o custom-columns='UID:.metadata.uid,PATH:.spec.source.path,SYNC:.status.sync.status,HEALTH:.status.health.status'
   kubectl get namespace "$app" -o custom-columns='UID:.metadata.uid'
   kubectl -n "$app" get pvc -o custom-columns='NAME:.metadata.name,UID:.metadata.uid,PV:.spec.volumeName,PHASE:.status.phase'
   ```

2. Check `argocd app diff zot` and `speedtest-tracker`: expect the Service
   selector in zot to gain `site: homelab`, nothing else.
3. Confirm amber zot is Ready in `zot-amber` and that `/v2/` responds on
   `192.168.0.2:5000`. Confirm the SSH user in inventory, then from `ansible/`:
   `ansible-playbook -i inventory/static.yml site.yml --tags k3s-registry-mirror --limit amber`
   (restarts `k3s-agent` on amber).
4. Rollback: restore amber's prior registry configuration before removing
   its mirror deployment. Revert path moves separately from controller
   safeguards. A Git revert cannot recover deleted storage.

#### Speedtest recovery after claim replacement

Keep the application offline until recovery is verified. Before the next
scheduled prune, preserve a known-good pre-migration snapshot of
`k8up-speedtest-tracker` or a separate VM backup. Verify the snapshot contains
both the config data and a nonempty PostgreSQL dump. Test the restore in
isolation using the original credentials. Check historical results before
cutover. The homelab overlay excludes its Secret, so Argo sync alone cannot
start the service. Restore access under controlled conditions only after the
data recovery plan is ready. See [K8up recovery](platform/k8up/readme.md#postgres-speedtest-tracker).

### 4. Observability + backups
1. Deploy `blackbox-exporter-amber` (automatic) and confirm Prometheus targets
   `blackbox-amber-*` are up.
2. Confirm `probe_success` in Prometheus and check Grafana's rule state.
3. After both stateful apps are ready, run a manual k8up Backup in each
   amber namespace with `spec.podConfigRef.name: amber` and the same
   bucket and pod security context as its Schedule. Confirm the backup job
   lands on amber and reaches SpicyNAS MinIO over SD-WAN. Use the same
   `PodConfig` for PVC restores. Restore a test document before importing
   family records.

### 5. Apps
Check `kubectl -n <ns> get pods -o wide` shows amber. Verify Speedtest Tracker
and Homepage from the parents' LAN. For the initial Paperless smoke test:

```sh
kubectl -n paperless-ngx-amber port-forward svc/paperless-ngx 8000:8000
```

Open `http://localhost:8000` and upload a test document. Set `PAPERLESS_URL`
to the final private HTTPS URL when it's ready, and add that URL to Homepage.

### 6. Migrate remaining apps (one PR per app)
Order by risk: homepage, magic, karakeep, package-watch-notification,
mc-router, the three Minecraft namespaces and bluemap last.
Per app: `git mv apps/<app> base/<app>`, strip `metadata.namespace` from base
files, move `namespace.yaml`, `ingress.yaml` and secrets into
`overlays/k3s/<app>/`, then diff
`kubectl kustomize` output against the old render. It must match. Watch
for `labels:` blocks rewriting existing selectors (speedtest-tracker's DB
broke this way in testing). Finally move `_template` under `base/` and drop the
`kubernetes/apps/*` generator entry.

### 7. Later
- Offsite: Backblaze B2 is $6.95/TB/month, first 10GB free, free egress up to
  3x stored. SpicyNAS -> B2 for the `k8up-*` buckets is likely under $1/month.
  Measure real bucket sizes first.
- Talos: plan a Kubernetes migration with a proven backup and restore
  before wiping amber's local-path volumes. Reuse the overlays after
  validating the control-plane, CNI, storage provisioner, node labels
  and taints on the target cluster.
- Control-plane SPOF: amber depends on the single `k3s` node, and a WAN outage
  leaves amber pods running but unmanaged. Taking `etcd-snapshot` backups is
  already on the README to-do list.
