# Cabin on k3s

The [application fork](https://github.com/spicyFajitas/livefreeandfly) contains the original Cabin
and Turbo Snow sources. Use the fork's `homelab/` build. The unmodified upstream site includes
a production Supabase configuration. This build uses an independent local PostgreSQL database
through [PGlite](https://pglite.dev/docs/api) and a Google OAuth client you control.

Argo CD discovers this directory on main. **The tunnel makes https://cabin.spicyfajitas.com public.**
The server checks active membership on each data request. A private calendar subscription
link also grants read access to that member's feed. Keep URLs out of shared logs.

## Before merging

1. Publish both images through the fork's Cabin homelab workflow. Use the workflow from
   the modified fork after reviewing the changes. Leave the upstream scheduled jobs disabled.
   Both deployment pins assume run 1. Check the actual `1.0.<run number>` tags and
   make sure the cluster can pull both packages. These manifests assume public GHCR images.
2. Create your own [Google web OAuth client](https://developers.google.com/identity/protocols/oauth2/web-server)
   with `https://cabin.spicyfajitas.com/callback` as the authorized redirect URI.
   If the consent screen is in testing, include the host and invited members as test users.
3. Edit the encrypted placeholders from the cookbooks root.

   ```sh
   sops kubernetes/k3s-homelab/apps/cabin/cabin.sops.yaml
   ```

   Set `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` and `OWNER_EMAIL`. Use the host's
   primary Google email. Placeholder values prevent startup. The owner setting only
   seeds an empty database. Manage later changes in House. Secret updates take effect
   at pod startup.
4. Check the rendered resources locally.

   ```sh
   kubectl kustomize kubernetes/k3s-homelab/apps/cabin | kubeconform -strict -summary -ignore-missing-schemas
   ```

## Operations

- The single writer stores PostgreSQL under `/data/pg` on `cabin-data`. Keep Recreate.
  K8up uses a [pod backup command](https://docs.k8up.io/k8up/how-tos/application-aware-backups.html)
  to capture a logical SQL dump in `k8up-cabin` nightly. Verify the first snapshot
  before entering real data. Raw copies of the running database are excluded.
  The dump contains rows from public and auth. Restore against the matching schema
  with empty tables in an isolated environment. Keep the dump private.
- The Python sidecar only mounts its own temporary storage and the rebuildable
  `cabin-snow` volume. The web container reads `/snow/public`. The sidecar receives
  no Google credentials and has no mount for house records.
- The first forecast can take several minutes. Check the snow container logs for
  failures, rate limits or partial mountain coverage. An unsuccessful region keeps
  its last published file. Rebuilding an empty cache requires weather provider access.
- After deployment check `/healthz`, sign in as the host, set the name and lease dates
  in House, and add one member. Confirm an unlisted account cannot sign in. Verify
  Tahoe and Northern Michigan and the update time for each forecast.
