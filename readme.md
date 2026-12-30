# Cookbooks

## Overview

This repo contains all of my homelab cookbooks and documentation, from ansible roles and docker-compose files to (crappy) kubernetes manifests and personal userscripts.

## Documentation

Want to render the docs site locally to preview changes before pushing? See [`docs/README.md`](docs/README.md) for setup and preview server instructions.

## Support

If you are testing containers and create "development" containers with the default usernames, passwords, and configurations, you will need to completely remove the images once you are ready to create production containers with properly secure usernames, passwords, and configurations.

Run `docker-compose down -v` from the directory your `docker-compose.yml` file is located in to shut down the docker containers and destroy the container data. The volumes outside the container mapped to the host will be safe - don't worry about data loss. Then, run `docker-compose up --build` to rebuild the containers with the proper passwords and configuration.

## Setup

```shell
git config --global user.name "John Doe"
git config --global user.email johndoe@example.com
```

## To Do

- [ ] SSO with [Authentik](https://goauthentik.io/)
- [ ] To-do list app, see [task management & to-do lists](https://github.com/awesome-selfhosted/awesome-selfhosted/blob/master/README.md#task-management--to-do-lists) in awesome-selfhosted
- [ ] k3s: back up the control-plane datastore (`k3s etcd-snapshot` or the SQLite file), single control plane is a SPOF
- [ ] NFS storage provisioner pointed at TrueNAS (app PVCs use `local-path` for now)
- [ ] PR diff preview for Kubernetes changes (currently schema/render validation only)
- [ ] Make vulnerability reports and SBOMs easier to interpret by matching findings to affected packages and highlighting severity and available fixes
- [ ] Secrets management other than SOPS?
- [ ] Better DNS for homelab
- [ ] Geo-ip blocking
- [ ] Crowdsec and crowdsec-waf?
- [ ] Contemplate upping `revisionHistoryLimit` to 2
- [ ] Add one off wins section for daily non-recurring wins
- [x] Switch the homelab worker to [Codex Remote Control](kubernetes/k3s-homelab/apps/claude/readme.md)

Multi-lab To Do's

- [ ] Argo CD: per-cluster targeting (cluster generator/ApplicationSet) instead of `directory.exclude` for cluster-specific platform components
- [ ] Multi-cluster failover: decide what "failover" means long-term (the DOKS cutover was manual)

## Current Maintainers

- [spicyFajitas](https://github.com/spicyFajitas)
