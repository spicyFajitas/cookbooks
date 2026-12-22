machine:
  kubelet:
    image: ghcr.io/siderolabs/kubelet:v{{ .KubernetesVersion }}
    extraMounts:
      - destination: /var/local-path-provisioner
        type: bind
        source: /var/local-path-provisioner
        options:
          - bind
          - rshared
          - rw
