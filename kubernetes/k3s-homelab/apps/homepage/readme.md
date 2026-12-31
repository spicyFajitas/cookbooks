# homepage

k3s deployment of [gethomepage/homepage](https://gethomepage.dev), replacing
the `homepage` docker_service on `docker-host`
(`ansible/roles/docker_services/`) -- part of the broader "gradually
transition everything from Docker to k3s" goal. Migrated 2026-07.

## Deprecated Links that I might want to add back in at some point

```yaml
        - Twingate:
            - abbr: TG
              href: https://spicynetwork.twingate.com/

        - Homepage Docs:
            - abbr: hp.dev
              href: https://gethomepage.dev/latest/

        - Homepage Icons:
            - abbr: icons
              href: https://dashboardicons.com/

        - Dashboard Icons:
            - abbr: icons
              href: https://dashboardicons.com/
```

## What's here

Kustomize-managed (`kustomization.yaml`) -- see `kubernetes/k3s-homelab/apps/_template/`
for the pattern this follows if you're scaffolding a new app:

- `namespace.yaml`
- `configmap.yaml` -- `services.yaml`, `bookmarks.yaml`, `widgets.yaml`,
  ported from `ansible/roles/docker_services/templates/homepage/*.yaml.j2`.
  Secret values that used to be Jinja2 vars (`{{ proxmox_api_key }}` etc)
  are now homepage's own `{{HOMEPAGE_VAR_x}}` substitution syntax, resolved
  from env vars at container start (works in any config file, see
  [gethomepage's docs](https://github.com/gethomepage/homepage/discussions/3403)).
  Editing this ConfigMap doesn't auto-restart the pod (no configMapGenerator
  here, to keep one pattern with the rest of `kubernetes/k3s-homelab/apps/`) --
  `kubectl -n homepage rollout restart deployment/homepage` after a change.
- `deployment.yaml` -- port 3000, `envFrom` the `homepage-vars` Secret
  (below), config mounted from the ConfigMap at `/app/config`,
  `serviceAccountName: homepage` for Kubernetes auto-discovery (RBAC in
  `rbac.yaml`). No `docker.sock` mount (unlike the old docker-compose
  version) -- nothing here uses Docker auto-discovery, and k3s nodes run
  containerd anyway. Health probes hit `/api/healthcheck` with an explicit
  `Host` header override matching the public hostname, since
  `HOMEPAGE_ALLOWED_HOSTS` would otherwise reject kubelet's pod-IP probe
  requests with a 403 and the pod would never go Ready.
- `service.yaml` -- ClusterIP, port 3000.
- `ingress.yaml` -- `homepage.spicyfajitas.com`. Has its own
  `external-dns-managed: "true"` record (see the file's own comment for
  why, and `kubernetes/k3s-homelab/platform/external-dns/readme.md`'s "Opting an
  Ingress/Service in" for the `target`/`cloudflare-proxied` annotations
  that actually make a tunnel-routed record work). No auth in front of it
  (your call, made explicitly when migrating this) -- anyone with the URL
  can view live Proxmox/Uptime-Kuma stats; the admin UIs it links to
  (Proxmox, TrueNAS, Cockpit) stay LAN-only regardless, since those are
  plain LAN IPs unreachable from outside.
- `rbac.yaml` -- ServiceAccount + ClusterRole + ClusterRoleBinding for
  Kubernetes auto-discovery (`kubernetes.yaml` in `configmap.yaml`:
  `mode: cluster`, `ingress: true`). Cluster-scoped by necessity (needs
  read access to Ingresses in every namespace, not just `homepage`'s own)
  -- the only cluster-scoped resources anywhere under `kubernetes/k3s-homelab/apps/`.
  Only `ingress: true` is enabled -- no Traefik `IngressRoute` CRD or
  Gateway API support, since nothing in this repo uses those, every app is
  a plain `networking.k8s.io/v1` Ingress.

## Kubernetes auto-discovery

Prefer Ingress annotations for apps in this cluster. Homepage discovers the
link from the Ingress host and uses `gethomepage.dev/name` as the display label.
Reserve static `services.yaml` entries for services without a local Ingress,
such as external services and apps in another cluster.

See `kubernetes/k3s-homelab/apps/mealie/ingress.yaml` for an example.

```yaml
metadata:
  annotations:
    gethomepage.dev/enabled: "true"
    gethomepage.dev/name: Mealie
    gethomepage.dev/group: Homelab # merges into an existing services.yaml group by name
    gethomepage.dev/pod-selector: app=mealie
    gethomepage.dev/icon: mealie.png
```

## Secret

Four values move from `ansible/roles/docker_services/vaults/production.yml`'s
`docker_services_secrets.homepage` into a SOPS-encrypted `SopsSecret`:
`HOMEPAGE_VAR_PROXMOX_API_TOKEN_ID`, `HOMEPAGE_VAR_PROXMOX_API_KEY`, `HOMEPAGE_VAR_KUMA_DOMAIN` -- see
`kubernetes/k3s-homelab/platform/sops-secrets-operator/readme.md` for how the encrypt
flow works. Edit the encrypted values from the repository root.

```bash
sops kubernetes/k3s-homelab/apps/homepage/homepage-vars.sops.yaml
```

## Deploy / update

The [apps ApplicationSet](../../argocd-apps/apps-appset.yaml) discovers
Homepage automatically. Kustomize includes the encrypted SopsSecret in
the same sync as the Deployment.

## Cutover checklist

1. After sync, confirm `homepage.spicyfajitas.com` loads and
   every widget (Proxmox, Uptime Kuma) renders real data, not just a
   blank/errored card.
2. Update Cloudflare DNS / anything still pointing at the old
   `10.100.10.20:3002` or `homepage.spicylab.dev` (the docker-compose
   version's `HOMEPAGE_ALLOWED_HOSTS`) to the new hostname.
3. Remove `homepage` from `ansible/roles/docker_services/tasks/main.yml`,
   delete `vars/homepage.yml` and `templates/homepage/`, and run
   `docker compose down` for it by hand on `docker-host` (matching how
   `mealie` was decommissioned -- see that role's tasks/main.yml comment).
   Leave `docker_services_secrets.homepage` in the vault untouched, same
   reasoning as the other trimmed services -- cheap to keep, no reason to
   dig through vault history if this ever needs rolling back.
