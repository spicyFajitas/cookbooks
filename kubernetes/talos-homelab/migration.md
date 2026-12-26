# Migrate the primary homelab from Ubuntu/K3s to Talos

Build a second VM on Proxmox, rehearse a restore there, then stop writes on
K3s and repeat the restore with final snapshots. Keep `k3s` (`10.100.10.12`)
intact until the new cluster has passed a backup and restore test.

**Stop before cutover if any Minecraft world, Karakeep data, Speedtest
configuration or Speedtest SQL dump cannot be restored.** A green backup
job alone is insufficient. Claude gets one recovery copy and a fresh home.

This is an operator runbook. The Terraform root and staged Argo CD
configuration below still need to be built. The inventory comes from
[the K3s manifests](../k3s-homelab/apps/); verify it against the live cluster.
Run shell examples in Bash from the repository root. Keep credentials,
recovery files, snapshot records and Terraform state outside this public repo.

## Recommendations

| Owner | Responsibility |
|---|---|
| Terraform + Proxmox API | VM hardware, NIC, disks, installation media and boot order only. |
| TOPF | Homelab machine configuration, encrypted cluster secrets and configuration drift checks. |
| tuppr through Argo CD | Talos and Kubernetes upgrades in separate maintenance windows. |
| Kubernetes Services + router | Traefik `ClusterIP` for Cloudflared; fixed Minecraft `NodePort`s behind the existing WAN ports. No MetalLB or extra LAN IPs required. |

## 1. Account for the data

| Namespace | Source | Recovery decision |
|---|---|---|
| `minecraft` | `minecraft-data` (20 GiB requested) | Restore the complete server directory, including Floodgate, Geyser and Xbox session data. |
| `minecraft-grass-gang` | `minecraft-data` (40 GiB) | Restore the complete server directory from this namespace's bucket. |
| `minecraft-masonadam` | `minecraft-data` (10 GiB) | Restore the complete server directory from this namespace's bucket. |
| `karakeep` | `karakeep-data` (10 GiB) | Restore `/data`, including SQLite and archived content. Rebuild `karakeep-meilisearch` from Admin Settings → Reindex. |
| `speedtest-tracker` | `speedtest-tracker-config` (1 GiB), `speedtest-tracker-db` (5 GiB) | Restore `/config` and import the logical dump into fresh PostgreSQL 18. Retain the original `APP_KEY` and database credentials. |
| `claude` | `claude-home` (20 GiB) | One manual backup, no Schedule. Redeploy with an empty home when wanted. |
| `magic` | `edhrec-analyzer-output`, `edhrec-analyzer-cache` | Both regenerable per the [app notes](../k3s-homelab/apps/magic/readme.md). Output already has backups. |
| `kernel-watch` | `kernel-watch-state` | Reset if repeat notifications are acceptable. The Git directory is `package-watch-notification`. |
| `monitoring` | Grafana, Prometheus, Loki | Check Grafana for UI-only dashboards, users and settings. Export anything needed privately. Starting fresh loses metrics and log history. |

BlueMap reads the three Minecraft claims; it has no separate world data.
Homepage and mc-router can be redeployed from Git. Check for manual Argo CD
credentials, certificate dependencies and any untracked workloads before
discarding the old VM.

[K8up schedules](../k3s-homelab/platform/k8up/schedules.yaml) already cover
all five required namespaces and Magic at 01:30 America/Los_Angeles.
Only [Karakeep's search index](../k3s-homelab/apps/karakeep/pvc.yaml) is
excluded in that namespace. The [Postgres pod](../k3s-homelab/apps/speedtest-tracker/postgres.yaml)
streams `pg_dump` to K8up; its raw PVC is deliberately excluded.

### Check the source

```bash
kubectl config get-contexts
# Set OLD_CONTEXT to the verified K3s context in this shell.
old() { kubectl --context "${OLD_CONTEXT:?Set the K3s context}" "$@"; }
new() { kubectl --context "${NEW_CONTEXT:?Set the Talos context}" "$@"; }
old get nodes -o wide
old get pvc -A
old get pv,storageclass
old get deploy,sts,cronjob,svc,ingress -A
old get schedules.k8up.io,backups.k8up.io,snapshots.k8up.io -A
old -n karakeep describe schedule.k8up.io backup
```

- [ ] Match live volumes, host mounts and external databases to the table.
  Measure actual disk usage, including sleeping servers and BlueMap tiles.
  Local-path requests are not quotas. Allow room for rehearsal, final data,
  logs, images and growth.
- [ ] Record running image digests, Git revisions, active workloads, router
  forwards, DNS records and LAN clients using `.12`. Keep application, plugin
  and database versions fixed through cutover.
- [ ] Verify an independent Proxmox restore point and access to the homelab
  age identity, MinIO credentials, Restic password and Cloudflare account.
  Check that the NAS can be reached without either Kubernetes cluster.
- [ ] Record baseline bookmark counts and sample archived pages, world names,
  known builds and player inventories. Capture Speedtest counts again after
  stopping writes.

### One-time Claude backup

Finish any active sessions and keep the deployment stopped during this copy.
Ensure Argo won't restart it. Check that MinIO permits the new `k8up-claude`
bucket. The [entrypoint](../k3s-homelab/apps/claude/config/entrypoint.sh)
copies SSH keys into the home directory: restrict access to this encrypted
repository and set a reminder to review retention. No recurring prune runs
for this bucket.

Define this helper once. It submits one K8up `Backup` on **K3s** per call.
Root is needed for private files. Submission returns before the job finishes.

```bash
backup_old() {
  local ns=${1:?Supply a source namespace}
  old -n "$ns" create -f - <<YAML
apiVersion: k8up.io/v1
kind: Backup
metadata:
  generateName: migration-
spec:
  podSecurityContext:
    runAsUser: 0
  backend:
    s3:
      bucket: k8up-$ns
YAML
}

backup_old claude
old -n claude get backups.k8up.io,jobs
```

Verify the Job and snapshot as described in section 4. Leave the old PVC
intact. Recover individual files only if needed. Keep the new deployment
disabled until wanted: its entrypoint retries remote control every 30 seconds.

## 2. Provision a separate Talos VM

Use a new `terraform/homelab/` root and independent state. The existing
[Proxmox root](../../terraform/proxmox/main.tf) manages an unrelated Ubuntu
clone with Telmate. Do not import or replace that VM or the K3s VM.

1. Confirm spare CPU, RAM and datastore capacity while both VMs run. Start
   with one schedulable control plane. The Minecraft requests alone total
   9 GiB RAM, with 15 GiB combined limits. Reserve an unused VM ID, MAC and
   LAN address on the correct bridge. Verify `pve`, `vmbr0`, gateway, subnet,
   DNS and datastore IDs in Proxmox. Use a DHCP reservation so the maintenance
   environment and installed OS are reachable at the same address.
2. Pin [bpg/proxmox](https://registry.terraform.io/providers/bpg/proxmox/latest/docs)
   and use a scoped API token for `https://10.100.10.10:8006/` with TLS
   verification. Use encrypted, locked, versioned state. Keep Talos machine
   secrets, client credentials and Kubernetes resources out of Terraform.
3. Attach a verified [Image Factory](https://factory.talos.dev/) ISO with
   `siderolabs/qemu-guest-agent`. Create a `proxmox_virtual_environment_vm`
   with VirtIO networking, separate OS and data disks, and `prevent_destroy`.
   Include both disks in VM backups. Boot the ISO for installation, then
   prefer the installed disk. Avoid waiting for guest-agent discovery before
   the maintenance environment is reachable.
4. Run `terraform fmt -check`, `terraform init`, `terraform validate` and
   review `terraform plan` in the new root. Proceed only if every change
   belongs to the new cluster. After provisioning, confirm a second plan
   proposes no replacements.

### First boot and TOPF handoff

Follow [Amber's install and credential handoff](../amber/amber.md) with
homelab-specific settings. `talosctl` handles the one-time bootstrap.

1. Inspect `talosctl get disks --insecure --nodes "$NEW_IP"` on the **new**
   maintenance IP. Match disk serials to Proxmox. Installation erases the
   selected OS disk. Use a distinct, stable selector for the data disk.
2. Generate and validate a fresh single-node config for `homelab` at
   `https://<reserved-IP>:6443`. Pin compatible Talos and Kubernetes versions
   and use the ISO's installer schematic. Enable control-plane scheduling,
   verify API SANs, retain Flannel and `cluster.local`, and avoid LAN/VPN
   overlaps. Include the storage configuration below before installation.
3. Apply the validated config to the maintenance IP, boot from disk,
   bootstrap etcd **once**, and retrieve a private kubeconfig. Detach the
   ISO through the VM configuration. Subsequent upgrades run in place.
4. Build `kubernetes/homelab/topf/` using [Amber's layout](../amber/topf/topf.yaml).
   Set the actual endpoint, node, versions, install disk, schematic, network
   and storage patches. Before the first TOPF command, import the original
   machine secrets with `talosctl gen secrets --from-controlplane-config`
   in a private directory. Encrypt the bundle with SOPS for the homelab age
   recipient before placing `secrets.yaml` in the TOPF directory. Back up
   the identity and bundle independently. Never copy Amber's credentials.
5. From the homelab TOPF directory, run `topf apply --dry-run`. Resolve
   unexpected differences before using `topf apply` for machine changes.
   Keep the pinned versions aligned with the running cluster.

### Storage

Configure a Talos user volume on the data disk. Expose its actual mount to
the kubelet with a shared bind mount. Point the default
[local-path provisioner](../amber/argocd-apps/platform-local-path-provisioner.yaml)
at the same directory. Amber uses `/var/local-path-provisioner` on its system
disk; adjust both paths for the new volume. Verify a test PVC survives pod
replacement and a VM reboot, and that its data lives on the second disk.

### Upgrades with tuppr

Adapt [Amber's API access patch](../amber/topf/all/05-tuppr-api-access.yaml)
and [tuppr Application](../amber/argocd-apps/platform-tuppr.yaml) to the
homelab paths. Limit `os:admin` access to `system-upgrade` and restrict who
can deploy there. Hold upgrade resources during migration. After cutover,
initialize both targets to the versions actually running.

Follow [Amber's upgrade sequence](../amber/upgrades.md). Check supported
upgrade paths, backups and the QEMU guest-agent schematic first. Review
version bumps manually: a Talos reboot takes this single node offline.
Change one `TalosUpgrade` or `KubernetesUpgrade` target at a time, watch
its status, and verify cluster health. Then update `talosVersion` and
`kubernetesVersion` in `topf.yaml` and run `topf apply --dry-run`. Use
tuppr for upgrades; changing TOPF's Kubernetes pin alone skips kube-proxy.

## 3. Bootstrap without activating production

Use separate, explicit kubeconfig contexts. Verify node IPs and distinct
cluster identities before making changes. Point `TALOSCONFIG` at the new
private client config.

```bash
old get nodes -o wide
new get nodes -o wide
old get ns kube-system -o jsonpath='{.metadata.uid}{"\n"}'
new get ns kube-system -o jsonpath='{.metadata.uid}{"\n"}'
talosctl --endpoints "$NEW_IP" --nodes "$NEW_IP" health
```

**Do not sync the K3s root or wildcard [ApplicationSet](../k3s-homelab/argocd-apps/apps-appset.yaml).**
It discovers every app. A new Minecraft StatefulSet defaults to one replica
even though the manifest omits `replicas`. The Minecraft app also creates
`external-dns/minecraft-ddns`. Use a separate staged root with an explicit
allowlist and a fixed Git revision. Keep the old cluster on its existing path.

1. Install Argo CD with the [homelab chart version and values](../k3s-homelab/argocd-apps/platform-argocd.yaml).
   Bootstrap the [SOPS operator and homelab age identity](../k3s-homelab/platform/sops-secrets-operator/readme.md)
   on Talos. Use the new context explicitly throughout. Verify reconciliation
   without printing Secret values.
2. Install local-path and metrics-server. Verify the storage test above.
3. Install Traefik using a pinned Helm chart. Translate
   [K3s HelmChartConfig](../k3s-homelab/platform/traefik/helmchartconfig.yaml)
   into chart values. Use `service.spec.type: ClusterIP` on Traefik chart
   v40+ for the in-cluster tunnel. Preserve ingress class `traefik`, JSON access logs,
   `traefik.kube-system.svc.cluster.local:80` for the tunnel and
   `traefik-metrics.kube-system.svc.cluster.local:9100` for Prometheus.
   Review forwarded-header trust against the new proxy network.
4. Install only the `k8up` chart Application from
   [platform-k8up.yaml](../k3s-homelab/argocd-apps/platform-k8up.yaml).
   Hold `k8up-config` until handoff: it creates the schedules. Once the
   namespace and CRDs exist, supply the existing encrypted credentials:

   ```bash
   new wait --for=condition=Established --timeout=180s \
     crd/sopssecrets.isindir.github.com crd/restores.k8up.io
   new apply -f kubernetes/k3s-homelab/platform/k8up/secrets/k8up-global.sops.yaml
   new -n k8up get pods
   new get schedules.k8up.io -A
   ```

5. Stage namespaces, PVCs, app secrets and ConfigMaps only. Keep writers,
   BlueMap, mc-router, Cloudflared, ExternalDNS, Minecraft DDNS, notification
   jobs, image updates and production ACME requests disabled. Check Pod
   Security Admission for storage helpers, K8up and the
   PostgreSQL `Unconfined` AppArmor workaround. Scope exceptions narrowly.

### Expose Minecraft without MetalLB

[K3s ServiceLB](https://docs.k3s.io/networking/networking-services#service-load-balancer)
uses a controller in the K3s cloud controller manager to create host-port
DaemonSets. Talos doesn't ship that controller. Running the Klipper image
alone won't reconcile `LoadBalancer` Services. With one VM and two ports,
use built-in [NodePort Services](https://kubernetes.io/docs/concepts/services-networking/service/#type-nodeport).

In **Talos-only overlays**, change `spec.type` to `NodePort` on the two
Services below. Set `spec.ports[0].nodePort` as shown, preserving `port`,
`targetPort`, protocol and selectors. Check `new get svc -A` for collisions
before reserving these example ports. Leave the K3s manifests intact.

| Service | Public port | Router destination |
|---|---|---|
| [mc-router](../k3s-homelab/apps/mc-router/service.yaml) | TCP 25565 | `<NEW_IP>:30565` TCP |
| [minecraft-bedrock](../k3s-homelab/apps/minecraft/bedrock-service.yaml) | UDP 19132 | `<NEW_IP>:30132` UDP |

The router must support destination port translation. Keep the VM address
reserved. Forward only these ports and restrict direct node access to the
intended networks. Test both protocols from outside the LAN after cutover.
LAN clients using the VM directly need the NodePorts; preserve the Java
hostname for mc-router. Check split DNS and NAT loopback separately.
Cloudflared reaches Traefik internally. Inventory any direct LAN clients of
ports 80/443 separately because `ClusterIP` won't expose them on the VM.

If the router cannot translate ports or LAN clients require the original
ports, use `hostPort` on the mc-router pod (TCP 25565) and the primary
Minecraft pod (UDP 19132) with `ClusterIP` Services. This preserves the
node ports used by K3s. Verify CNI port mapping and Pod Security admission,
avoid port conflicts, and use `Recreate` for the single mc-router Deployment
so a rolling update cannot stall waiting for the occupied host port.

## 4. Rehearse recovery on Talos

Record elapsed time and use it to set the maintenance window. Restore into
isolated rehearsal claims first. Block public access and outbound side effects
such as notifications, Xbox sessions and scheduled tests. Keep rehearsal
writes out of the final claims. A local-path PVC may remain `Pending` until
the restore Job or another consumer is scheduled.

### Select snapshots

Use Restic from a private recovery machine with working MinIO and Restic
credentials supplied by a password manager. For each namespace, verify
the snapshot timestamp, paths, size and contents. Record full IDs privately.
Speedtest SQL and config may have different snapshot IDs. A new cluster
won't have the source cluster's Snapshot objects.

```bash
repo() {
  export RESTIC_REPOSITORY="s3:http://10.100.10.15:30320/k8up-${1:?namespace}"
}
repo karakeep
restic snapshots
restic check
restic ls "${SNAPSHOT_ID:?Choose the verified snapshot for this bucket}"
```

Check the actual restore result for each required dataset. Use `restic check
--read-data` when possible to verify stored data as well as metadata.

### Restore a file-backed claim

Use the [K8up folder restore](../k3s-homelab/platform/k8up/readme.md) with
an explicit snapshot. Confirm the installed CRD with `new explain
restore.spec.restoreMethod.folder`. Use an empty destination; restoring over
a previous attempt can leave extra files. The first argument selects both
the namespace and the source bucket. The second selects the target PVC.

```bash
restore_new() {
  local ns=${1:?namespace} claim=${2:?empty target PVC} id=${3:?snapshot ID}
  new -n "$ns" create -f - <<YAML
apiVersion: k8up.io/v1
kind: Restore
metadata:
  generateName: migration-
spec:
  snapshot: "$id"
  podSecurityContext:
    runAsUser: 0
  restoreMethod:
    folder:
      claimName: $claim
  backend:
    s3:
      bucket: k8up-$ns
YAML
}

# Example: create this scratch claim in karakeep before running.
restore_new karakeep karakeep-rehearsal "$KARAKEEP_ID"
new -n karakeep get restores.k8up.io,jobs
```

Wait for successful completion and inspect the volume read-only before
starting its consumer. Verify ownership, permissions and directory depth.
For Minecraft, `server.properties`, the worlds and `plugins/` must be at
the claim root. A nested `data/minecraft-data/` can cause a fresh world
to be generated. Check Karakeep's SQLite integrity on a disposable copy,
then test sign-in, bookmarks, archived pages and reindexing.

### Restore Speedtest Tracker

Restore `speedtest-tracker-config` with the folder procedure. Reconcile
the original SOPS secret. Start **only** `deployment/speedtest-tracker-db`
on an empty database claim. Verify the destination context, database and
role. The dump includes `DROP` statements. Never feed it to the source.

```bash
repo speedtest-tracker
restic snapshots
restic ls "${SQL_ID:?Select the verified SQL snapshot}"
new -n speedtest-tracker rollout status deployment/speedtest-tracker-db
new -n speedtest-tracker exec deployment/speedtest-tracker-db -- \
  psql -X -U speedy -d speedtest_tracker -c 'SELECT current_database(), current_user;'
```

Use a new private directory on encrypted storage outside the checkout.
Set `DUMP_PATH` to the exact SQL file path from `restic ls`. Run only after
confirming the destination above. On failure, start over with a fresh target.

```bash
(
  set -eu
  umask 077
  work=$(mktemp -d "${RECOVERY_DIR:?Private recovery directory}/speedtest.XXXXXXXX")
  restic dump "$SQL_ID" "${DUMP_PATH:?Verified SQL path}" > "$work/dump.sql"
  test -s "$work/dump.sql"
  new -n speedtest-tracker exec -i deployment/speedtest-tracker-db -- \
    psql -X -v ON_ERROR_STOP=1 -U speedy -d speedtest_tracker < "$work/dump.sql"
)
```

Compare the source and restored history before starting the app. Check
the schema first if table names differ. Remove the temporary SQL copy
after verification according to your recovery storage policy.

```bash
history_check() {
  "$1" -n speedtest-tracker exec deployment/speedtest-tracker-db -- \
    psql -X -U speedy -d speedtest_tracker \
    -c 'SELECT count(*), min(created_at), max(created_at) FROM results;'
}
history_check old
history_check new
```

During rehearsal compare against the snapshot time. At final restore the
counts and date range must match exactly. Test login and historical graphs.

## 5. Maintenance window

### Freeze and capture the final state

1. Announce downtime. Freeze Git changes and pause automated sync for
   affected source Applications and their parent reconcilers. Pause image
   updates, scheduled writes and backup pruning. Confirm no jobs overlap
   the manual backups. Record the previous state for rollback.
2. Block both Minecraft forwards and LAN joins. Stop `mc-router` first.
   Flush saves on running servers, gracefully stop each `sts/minecraft` and
   wait for clean shutdown. Leave sleeping servers asleep. Stop BlueMap.
3. Block application writes, stop Karakeep so SQLite is closed, and stop
   `deployment/speedtest-tracker`. **Keep PostgreSQL running** for K8up's
   annotated dump. Verify no writers restarted. Run `history_check old`.
4. Submit one final backup per required namespace using `backup_old` from
   section 1. Run serially if capacity is tight. Check each Job and inspect
   its new snapshots in Restic before continuing.

   ```bash
   backup_old minecraft
   backup_old minecraft-grass-gang
   backup_old minecraft-masonadam
   backup_old karakeep
   backup_old speedtest-tracker
   old get backups.k8up.io,jobs -A
   ```

5. Record each final snapshot ID separately. Verify that the SQL dump and
   config both exist. Stop source PostgreSQL, DNS writers and the tunnel.
   Take a final quiesced Proxmox backup and keep the source VM powered off
   with automatic startup disabled. Verify the old tunnel is disconnected.

### Restore and test privately

Repeat section 4 with **fresh final claims** and the verified final IDs.
Compare the restored SQL history with the recorded source figures.

```bash
restore_new minecraft minecraft-data "$MINECRAFT_ID"
restore_new minecraft-grass-gang minecraft-data "$GRASS_GANG_ID"
restore_new minecraft-masonadam minecraft-data "$MASONADAM_ID"
restore_new karakeep karakeep-data "$KARAKEEP_ID"
restore_new speedtest-tracker speedtest-tracker-config "$CONFIG_ID"
new get restores.k8up.io,jobs -A
```

- [ ] Verify all five file restores and complete the separate SQL import.
- [ ] Start Karakeep, rebuild search, check bookmark counts and archived
  pages. Verify Speedtest history, login and application settings.
- [ ] Start each Minecraft server privately. Check known builds, dimensions,
  player inventories, whitelists and plugins. Verify BlueMap and mc-router
  hostname routing. Confirm no new empty worlds appeared.
- [ ] Test Traefik with local hostname overrides. Verify certificates, access
  restrictions and intended public hosts before enabling the wildcard tunnel.
- [ ] Confirm rollback is still possible before allowing production writes.

### Hand over traffic and schedules

| Traffic | Action |
|---|---|
| Web | Start the new Cloudflared connector only after the old one has disconnected. The shared tunnel distributes requests across active connectors. |
| DNS | Retain `txtOwnerId: k3s-homelab`, opt-in annotation and `upsert-only` policy. Start only one ExternalDNS and one `external-dns/minecraft-ddns`. |
| Java | Move WAN TCP 25565 from `.12` to `<NEW_IP>:30565` TCP. Test `minecraft`, `gg` and `masonadam` under `spicyfajitas.com`. |
| Bedrock | Move WAN UDP 19132 to `<NEW_IP>:30132` UDP. Test an actual Bedrock join after the idle timeout. |
| LAN | Update clients using `.12`, including Grafana `30300` and Magic metrics `30852` if still used. |

The [primary Minecraft Service](../k3s-homelab/apps/minecraft/service.yaml)
allows scale-down despite the [Bedrock notes](../k3s-homelab/apps/minecraft/readme.md).
UDP bypasses mc-router. If Bedrock must always work, set the primary
Service's `mc-router.itzg.me/autoScaleDown` to `"false"` in the target
configuration and keep that server running. Check the other two wake on join.

Enable the normal app set only after reviewing its diff against the staged
resources. Resume CronJobs, monitoring, notifications and image updates.
Enable `k8up-config` on Talos alone. Confirm the scheduled SQL dump and
all required PVC snapshots, restore a sample into an isolated claim, and
verify Proxmox backs up both disks. Keep the old VM for at least 14 days
and until these checks pass.

## 6. Rollback

**Before production writes:** stop target workloads, tunnel, DNS controllers
and scheduled jobs. Restore the original forwards while traffic is blocked.
Boot K3s, resume its recorded workloads and controllers, verify data and
routes privately, then reopen traffic. Confirm one active tunnel and backup
scheduler.

**After production writes:** block traffic and freeze Talos writers first.
Capture and verify fresh backups, including a logical dump while PostgreSQL
is running. Preserve both VMs. Restore changed data into clean, isolated
K3s destinations and compare it with the frozen Talos source before switching
back. If the latest writes cannot be recovered, keep traffic closed and
resolve the discrepancy before choosing a recovery point.
