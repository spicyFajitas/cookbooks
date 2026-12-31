# cloudflared

Routes public internet traffic into the cluster without exposing the
router/port-forwarding. Points at Traefik (`kube-system/traefik:80`), not
at any specific app -- Traefik's own Ingress Host-based routing decides
where a request actually goes, so exposing a new app never touches this
component.

## 1. Create the tunnel (Cloudflare dashboard)

1. Cloudflare dashboard -> **Zero Trust** -> **Networks** -> **Tunnels** ->
   **Create a tunnel**
2. Connector type: **Cloudflared**
3. Name it something identifiable, e.g. `k3s-homelab`
4. On the "Install and run a connector" step, skip the install command --
   just copy the **token** shown (the long string after `--token`, not the
   whole command). That's what goes in the Secret below.
5. Add a **Published application route** for each wildcard on the same tunnel:
   - `*.spicyfajitas.com`
   - `*.adfulton.com`

   Use `HTTP` → `traefik.kube-system.svc.cluster.local:80` for both. Leave the
   HTTP Host Header blank so Traefik receives the requested hostname.

## 2. Secret

SOPS-encrypted and checked into git as of 2026-07
(`secrets/cloudflare-tunnel-token.sops.yaml`) -- see
`kubernetes/k3s-homelab/platform/sops-secrets-operator/readme.md` for how that works.
To (re)populate it with the real value:

```bash
sops kubernetes/k3s-homelab/platform/cloudflared/secrets/cloudflare-tunnel-token.sops.yaml
kubectl apply -f kubernetes/k3s-homelab/platform/cloudflared/secrets/cloudflare-tunnel-token.sops.yaml
```

## 3. Deploy

```bash
kubectl apply -f namespace.yaml
kubectl apply -f deployment.yaml
kubectl -n cloudflared rollout status deployment/cloudflared
```

## Verify

```bash
kubectl -n cloudflared logs deploy/cloudflared --tail=30
```

Look for `Registered tunnel connection`. Test a matching Ingress on each
domain from outside the LAN:

```bash
curl -I https://homepage.spicyfajitas.com/
curl -I https://mealie.adfulton.com/
```

## Wildcard DNS

ExternalDNS publishes both proxied wildcard CNAMEs from `wildcard-dns.yaml`
to the k3s tunnel. Both zones need to be in the tunnel's Cloudflare account.
Check that ExternalDNS and cert-manager have Zone Read and DNS Edit for
both zones. The published routes above match the same two wildcards.

At cutover, verify the wildcard in Cloudflare and remove any old exact DNS
record for `mealie.adfulton.com` pointing to the droplet or Amber. An exact
record takes precedence over the wildcard. Remove any old Mealie route on
Amber after verifying the k3s endpoint.

## Status

- `magic.spicyfajitas.com` cut over from DigitalOcean to this tunnel,
  2026-07 -- see `kubernetes/k3s-homelab/apps/magic/readme.md`.
- 1 replica (down from an original 2) -- each replica is its own connector
  in the Cloudflare dashboard, and running 2 was more dashboard noise than
  redundancy was worth for a personal app. Bump back up if that tradeoff
  changes.
- Secrets now SOPS-encrypted in git (`kubernetes/k3s-homelab/platform/sops-secrets-operator/`),
  no longer manual-create-only.
