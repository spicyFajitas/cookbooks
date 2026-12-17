#!/usr/bin/env bash
set -euo pipefail

arch="$(dpkg --print-architecture)"

# renovate: datasource=github-releases depName=getsops/sops
SOPS_VERSION="v3.13.3"
# renovate: datasource=github-releases depName=yannh/kubeconform
KUBECONFORM_VERSION="v0.8.0"

pip install --user -r .devcontainer/requirements.txt

sudo curl -fsSL -o /usr/local/bin/sops \
  "https://github.com/getsops/sops/releases/download/${SOPS_VERSION}/sops-${SOPS_VERSION}.linux.${arch}"
sudo chmod +x /usr/local/bin/sops

curl -fsSL "https://github.com/yannh/kubeconform/releases/download/${KUBECONFORM_VERSION}/kubeconform-linux-${arch}.tar.gz" \
  | sudo tar -xz -C /usr/local/bin kubeconform

pre-commit install-hooks || true
