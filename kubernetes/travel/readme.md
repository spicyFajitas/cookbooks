# Travel lab

Throwaway k3s clusters on Proxmox (ThinkCentre M93p), isolated from the homelab.
Do not apply `kubernetes/argocd-apps/root.yaml` here.

Replace `<...>` values. Don't commit them; this repo is public.

## One-time setup

### Tailscale

In the access policy, add `tag:travel` and make sure no rule lets it connect out.
Compare with the current policy before replacing any rule:

```json
"tagOwners": { "tag:travel": ["autogroup:admin"] },
"grants": [{ "src": ["autogroup:member"], "dst": ["*"], "ip": ["*"] }]
```

Create an auth key: reusable, not ephemeral, tagged `tag:travel`.

### Host

1. In the BIOS, enable virtualization and set the machine to power on after power loss.
2. Install Proxmox VE.
3. Copy your public key from your laptop:

   ```shell
   ssh-copy-id root@<pve-lan-ip>
   scp ~/.ssh/id_ed25519.pub root@<pve-lan-ip>:/root/laptop.pub
   ```

4. On the Proxmox host, join Tailscale:

   ```shell
   curl -fsSL https://tailscale.com/install.sh | sh
   tailscale up --auth-key=<key> --advertise-tags=tag:travel --accept-dns=false
   ```

5. On the Proxmox host, create the VM template:

   ```shell
   wget https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img
   qm create 9000 --name ubuntu-2404 --memory 8192 --cores 4 --cpu host \
     --net0 virtio,bridge=vmbr0 --scsihw virtio-scsi-single --serial0 socket --vga serial0
   qm set 9000 --scsi0 local-lvm:0,import-from=/root/noble-server-cloudimg-amd64.img
   qm set 9000 --ide2 local-lvm:cloudinit --boot order=scsi0
   qm set 9000 --ciuser ubuntu --sshkeys /root/laptop.pub
   qm template 9000
   ```

## Create a cluster

Run from the repo root on your laptop. `<pve>` is the host's Tailscale name and
`<vm-ip>` is an unused LAN address outside the DHCP range.

1. Create the VM:

   ```shell
   ssh root@<pve> "qm clone 9000 200 --name travel-1 --full \
     && qm resize 200 scsi0 40G \
     && qm set 200 --ipconfig0 ip=<vm-ip>/24,gw=<gateway> --nameserver 1.1.1.1 --onboot 1 \
     && qm start 200"
   ```

2. Join it to Tailscale (allow a minute for boot):

   ```shell
   ssh -J root@<pve> ubuntu@<vm-ip>
   curl -fsSL https://tailscale.com/install.sh | sh
   sudo tailscale up --auth-key=<key> --advertise-tags=tag:travel --hostname=travel-1
   exit
   ```

3. Install k3s:

   ```shell
   (cd ansible && ansible all -i 'travel-1,' -u ubuntu -b \
     -m ansible.builtin.include_role -a name=k3s_server \
     -e '{"k3s_server_install_args": "--tls-san travel-1"}')
   ```

4. Save the kubeconfig:

   ```shell
   ssh ubuntu@travel-1 sudo cat /etc/rancher/k3s/k3s.yaml \
     | sed 's/127.0.0.1/travel-1/; s/: default$/: travel-1/' > ~/.kube/travel-1.yaml
   chmod 600 ~/.kube/travel-1.yaml
   ```

5. Install Argo CD, then apply the root app:

   ```shell
   export KUBECONFIG=~/.kube/travel-1.yaml
   helm install argocd argo-cd --repo https://argoproj.github.io/argo-helm --version 10.20.4 \
     -n argocd --create-namespace -f kubernetes/platform/argocd/values.yaml --wait
   kubectl apply -f kubernetes/travel/root.yaml
   ```

## Argo CD UI

```shell
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d
kubectl -n argocd port-forward svc/argocd-server 8080:80
```

Open <http://localhost:8080> and log in as `admin`.

## Add an app

Add `kubernetes/travel/apps/<name>/` and push to `main`. Don't add SOPS secrets without
a separate travel age key: `.sops.yaml` would encrypt them with the homelab key.

## Destroy a cluster

```shell
ssh root@<pve> "qm stop 200 && qm destroy 200 --purge"
rm ~/.kube/travel-1.yaml
ssh-keygen -R travel-1
ssh-keygen -R <vm-ip>
```

Then remove `travel-1` in the Tailscale admin console.
