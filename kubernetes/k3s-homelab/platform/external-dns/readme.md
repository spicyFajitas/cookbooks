# external-dns

Single instance, Cloudflare provider, watching `service` and `ingress`
sources -- auto-creates DNS records for anything opted in, instead of
hand-editing Cloudflare's dashboard. `domainFilters` in `values.yaml`
scopes it to `spicyfajitas.com` and `adfulton.com`, even though the Cloudflare token
itself has "all zones" access (see
`kubernetes/k3s-homelab/platform/cert-manager/readme.md`) -- that filter is the actual
safety boundary, not the token's scope.

**Opt-in only** (`annotationFilter: "external-dns-managed=true"` in
`values.yaml`): an Ingress/Service is only touched if it carries
`external-dns-managed: "true"` as an annotation. Nothing is managed by
default. Found out the hard way (2026-07) that there's no reliable
per-resource "exclude me" annotation in this chart/version -- opt-in via
`annotationFilter` is the real, documented mechanism. Anything meant to be
reached through the cloudflared tunnel (`kubernetes/k3s-homelab/platform/cloudflared/`)
should specifically **not** opt in -- the tunnel's own Public Hostname
config owns that DNS, and having both fight over the same record is how a
very confusing debugging session happened (external-dns silently
recreating a manually-deleted record every ~1 minute looked exactly like,
and got mistaken for, Cloudflare-side DNS unreliability).

## Secret

Same Cloudflare API token as `kubernetes/k3s-homelab/platform/cert-manager/`, but
Secrets are namespace-scoped, so it needs its own copy here. SOPS-encrypted
and checked into git as of 2026-07
(`secrets/cloudflare-api-token.sops.yaml`) -- see
`kubernetes/k3s-homelab/platform/sops-secrets-operator/readme.md` for how that works.
To (re)populate it with the real value:

```bash
sops kubernetes/k3s-homelab/platform/external-dns/secrets/cloudflare-api-token.sops.yaml
kubectl apply -f kubernetes/k3s-homelab/platform/external-dns/secrets/cloudflare-api-token.sops.yaml
```

## Install

```bash
helm repo add external-dns https://kubernetes-sigs.github.io/external-dns/ --force-update
helm repo update external-dns

kubectl apply -f namespace.yaml

helm install external-dns external-dns/external-dns \
  --namespace external-dns \
  --version 1.21.1 \
  -f values.yaml \
  --wait --timeout 180s
```

## The `crd` source

`sources` includes `crd` in addition to `service`/`ingress` -- lets a plain
`DNSEndpoint` object declare an exact DNS record with no backing
Ingress/Service. The tunnel uses it for the
`*.spicyfajitas.com` and `*.adfulton.com` wildcard records
(`kubernetes/k3s-homelab/platform/cloudflared/wildcard-dns.yaml`). Same
`annotationFilter` opt-in applies to it (needs
`external-dns-managed: "true"` on the `DNSEndpoint` itself).

## Opting an Ingress/Service in

For a genuinely internal-only name that should resolve to a private LAN IP
(see `.claude-plan.md`'s DNS backend decision) -- this is external-dns's
actual default behavior, deriving the target from the Ingress's own
LoadBalancer IP:

```yaml
metadata:
  annotations:
    external-dns-managed: "true"
    external-dns.kubernetes.io/cloudflare-proxied: "false"
```

Public apps covered by the tunnel wildcards only need an Ingress. Leave
ExternalDNS annotations off those Ingresses. For an explicit tunnel record,
both `target` and `cloudflare-proxied: "true"` must be **explicit** --
despite what an earlier version of this doc claimed, omitting
`cloudflare-proxied` does NOT default to proxied (confirmed via
external-dns's own startup config log, `CloudflareProxied:false`). Without
an explicit `target`, external-dns derives one from the Ingress's
LoadBalancer IP (a private `10.x` address) and creates an unproxied `A`
record pointing at it -- resolves fine on the LAN, completely unreachable
from the public internet, since Cloudflare's edge can't dial a private IP
regardless of proxy status. Found 2026-07 the hard way migrating
`kubernetes/k3s-homelab/apps/homepage/`: see that app's `ingress.yaml` for a real,
working example.

```yaml
metadata:
  annotations:
    external-dns-managed: "true"
    external-dns.kubernetes.io/target: <tunnel-id>.cfargotunnel.com
    external-dns.kubernetes.io/cloudflare-proxied: "true"
```

## Verify

```bash
kubectl -n external-dns logs deploy/external-dns --tail=50
```

Should show it discovering the Cloudflare zone and, once something is
opted in, reconciling records for it -- and *only* for opted-in resources.

## Upgrading

```bash
helm repo update external-dns
helm upgrade external-dns external-dns/external-dns \
  --namespace external-dns -f values.yaml --version <new-version>
```
