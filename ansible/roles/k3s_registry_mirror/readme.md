# k3s_registry_mirror

Points each k3s node's containerd at the zot pull-through cache running on that
node (`kubernetes/base/zot/` and the site overlays). containerd falls back to the upstream registry if
zot is down.

Deploy zot first. This restarts k3s on each node whose config changes, one node
at a time. From `ansible/`:

```shell
ANSIBLE_VAULT_PASSWORD_FILE=vault-pass.txt ansible-playbook \
  -i inventory/static.yml site.yml --tags k3s-registry-mirror --limit amber
```
