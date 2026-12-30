FROM node:26.15.1-trixie-slim AS codex

# renovate: datasource=npm depName=@openai/codex
ARG CODEX_VERSION=0.180.0
WORKDIR /build
RUN npm install --ignore-scripts --no-audit --no-fund "@openai/codex@${CODEX_VERSION}" \
 && cp -a node_modules/@openai/codex-linux-*/vendor/* /opt/codex \
 && /opt/codex/bin/codex --version \
 && /opt/codex/bin/codex app-server --listen unix:// --remote-control --help >/dev/null \
 && test_home="$(mktemp -d)" \
 && HOME="$test_home" CODEX_HOME="$test_home" /opt/codex/bin/codex app-server daemon update --from-cli --yes \
 && rm -rf "$test_home"

FROM debian:13.8-slim

ARG TARGETARCH=amd64
# renovate: datasource=github-releases depName=kubernetes/kubernetes
ARG KUBECTL_VERSION=v1.38.0
# renovate: datasource=github-releases depName=yannh/kubeconform
ARG KUBECONFORM_VERSION=v0.8.0
# renovate: datasource=github-releases depName=getsops/sops
ARG SOPS_VERSION=v3.13.3
# renovate: datasource=github-releases depName=helm/helm
ARG HELM_VERSION=v4.3.3
# renovate: datasource=github-releases depName=hashicorp/terraform
ARG TERRAFORM_VERSION=v1.17.3

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      age bash ca-certificates curl git jq less nano openssh-client procps \
      python3 python3-venv ripgrep tmux unzip \
 && rm -rf /var/lib/apt/lists/*

RUN set -eux; \
    cd /tmp; \
    curl -fsSLo /usr/local/bin/kubectl "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/${TARGETARCH}/kubectl"; \
    curl -fsSL "https://github.com/yannh/kubeconform/releases/download/${KUBECONFORM_VERSION}/kubeconform-linux-${TARGETARCH}.tar.gz" | tar -xz -C /usr/local/bin kubeconform; \
    curl -fsSLo /usr/local/bin/sops "https://github.com/getsops/sops/releases/download/${SOPS_VERSION}/sops-${SOPS_VERSION}.linux.${TARGETARCH}"; \
    curl -fsSL "https://get.helm.sh/helm-${HELM_VERSION}-linux-${TARGETARCH}.tar.gz" | tar -xz --strip-components=1 -C /usr/local/bin "linux-${TARGETARCH}/helm"; \
    curl -fsSLo terraform.zip "https://releases.hashicorp.com/terraform/${TERRAFORM_VERSION#v}/terraform_${TERRAFORM_VERSION#v}_linux_${TARGETARCH}.zip"; \
    unzip -o terraform.zip terraform -d /usr/local/bin; \
    rm terraform.zip; \
    chmod +x /usr/local/bin/*

COPY requirements.txt /tmp/requirements.txt
RUN python3 -m venv /opt/py \
 && /opt/py/bin/pip install --no-cache-dir -r /tmp/requirements.txt \
 && rm /tmp/requirements.txt

COPY --from=codex /opt/codex/ /opt/codex/
RUN ln -s /opt/codex/bin/codex /usr/local/bin/codex
ENV PATH="/home/dev/.local/bin:/opt/py/bin:${PATH}"

RUN useradd --create-home --uid 1000 --shell /bin/bash dev
USER dev
WORKDIR /home/dev
