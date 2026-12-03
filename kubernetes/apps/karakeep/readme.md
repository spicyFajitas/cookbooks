# karakeep

[Karakeep](https://karakeep.app) (formerly Hoarder), bookmark / read-later
app at <https://karakeep.spicyfajitas.com>. Based on upstream's
[Kubernetes install](https://docs.karakeep.com/installation/kubernetes),
reworked into this repo's layout: pinned tags instead of `:release`, a
SopsSecret instead of kustomize's `secretGenerator`, ClusterIP + Ingress
instead of a LoadBalancer.

## What's here

- `01-pvc.yaml` -- `karakeep-data` (SQLite DB + archived assets, backed up
  by k8up) and `karakeep-meilisearch` (search index, not backed up).
- `02-meilisearch.yaml` -- search backend, keyed with `MEILI_MASTER_KEY`.
- `03-chrome.yaml` -- headless Chrome the crawler drives over CDP (:9222)
  for screenshots and full-page archives.
- `04-deployment.yaml` -- the web app + background workers (one container).
- `05-ingress.yaml` -- through the tunnel wildcard, listed on homepage.
- `secrets/karakeep.sops.yaml` -- `NEXTAUTH_SECRET`, `MEILI_MASTER_KEY`,
  generated randomly and already encrypted.

## First deploy

The SopsSecret isn't in `kustomization.yaml`; apply it by hand once (Argo
CD creates the namespace, or create it first):

```bash
kubectl apply -f kubernetes/apps/karakeep/secrets/karakeep.sops.yaml
```

Then sign up at <https://karakeep.spicyfajitas.com> -- **the first account
becomes admin**. After that, set `DISABLE_SIGNUPS` to `"true"` in
`04-deployment.yaml`; it's publicly reachable through the tunnel.

## Optional: AI tagging / summaries

Add `OPENAI_API_KEY` to the SopsSecret (`sops kubernetes/apps/karakeep/secrets/karakeep.sops.yaml`),
or point `OPENAI_BASE_URL` / `INFERENCE_TEXT_MODEL` / `INFERENCE_IMAGE_MODEL`
at an Ollama-compatible endpoint. See
<https://docs.karakeep.com/configuration/environment-variables>.

## Upgrades

Renovate bumps all three image tags. Keep Meilisearch on whatever version
upstream's `docker/docker-compose.yml` pins -- a major Meilisearch bump
needs a dump/import or a fresh index (Admin Settings -> Reindex).

## Backups

k8up file-copies `karakeep-data` at 01:30 (SQLite in WAL mode; restore
replays the WAL). After restoring, rebuild the search index from Admin
Settings -> Reindex.
