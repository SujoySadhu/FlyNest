# Jenkins for FlyNest CI (ADR-0019): LTS, plus the Docker CLI, BuildKit, the AWS CLI
# the security gate tools (Trivy, Gitleaks, Syft, Cosign) and the DEV release tools (Kustomize, kubectl).
# The Docker engine itself stays on the ops VM; Jenkins talks to it through its socket.
FROM jenkins/jenkins:2.580.2-lts-jdk21@sha256:74401de6a6f92e1afe1b02d1c8e3d0c33f263bfb5275dd8813f9150355f2367b

USER root

# Docker CLI and BuildKit (docker-buildx-plugin) from Docker's own Debian repository.
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl gnupg unzip \
 && install -m 0755 -d /etc/apt/keyrings \
 && curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc \
 && . /etc/os-release \
 && echo "deb [signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/debian ${VERSION_CODENAME} stable" \
    > /etc/apt/sources.list.d/docker.list \
 && apt-get update \
 && apt-get install -y --no-install-recommends docker-ce-cli docker-buildx-plugin \
 && rm -rf /var/lib/apt/lists/*

# AWS CLI v2, for the ECR login.
RUN curl -fsSL https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip -o /tmp/awscli.zip \
 && unzip -q /tmp/awscli.zip -d /tmp \
 && /tmp/aws/install \
 && rm -rf /tmp/aws /tmp/awscli.zip

# The security gates (ADR-0012, ADR-0013). Each tool is pinned to one version and checked against
# the checksum file published with that release: a changed or broken download stops the build.
# "sha256sum --check --ignore-missing" checks only the file we downloaded, and fails if it is not listed.
WORKDIR /tmp/tools

# Trivy: image scan for vulnerabilities and secrets.
ARG TRIVY_VERSION=0.77.0
RUN curl -fsSLO https://github.com/aquasecurity/trivy/releases/download/v${TRIVY_VERSION}/trivy_${TRIVY_VERSION}_Linux-64bit.tar.gz \
 && curl -fsSLO https://github.com/aquasecurity/trivy/releases/download/v${TRIVY_VERSION}/trivy_${TRIVY_VERSION}_checksums.txt \
 && sha256sum --check --ignore-missing trivy_${TRIVY_VERSION}_checksums.txt \
 && tar -xzf trivy_${TRIVY_VERSION}_Linux-64bit.tar.gz -C /usr/local/bin trivy \
 && rm -f /tmp/tools/*

# Gitleaks: secret scan of the Git commits.
ARG GITLEAKS_VERSION=8.28.0
RUN curl -fsSLO https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/gitleaks_${GITLEAKS_VERSION}_linux_x64.tar.gz \
 && curl -fsSLO https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/gitleaks_${GITLEAKS_VERSION}_checksums.txt \
 && sha256sum --check --ignore-missing gitleaks_${GITLEAKS_VERSION}_checksums.txt \
 && tar -xzf gitleaks_${GITLEAKS_VERSION}_linux_x64.tar.gz -C /usr/local/bin gitleaks \
 && rm -f /tmp/tools/*

# Syft: SBOM (the list of every package inside an image).
ARG SYFT_VERSION=1.42.4
RUN curl -fsSLO https://github.com/anchore/syft/releases/download/v${SYFT_VERSION}/syft_${SYFT_VERSION}_linux_amd64.tar.gz \
 && curl -fsSLO https://github.com/anchore/syft/releases/download/v${SYFT_VERSION}/syft_${SYFT_VERSION}_checksums.txt \
 && sha256sum --check --ignore-missing syft_${SYFT_VERSION}_checksums.txt \
 && tar -xzf syft_${SYFT_VERSION}_linux_amd64.tar.gz -C /usr/local/bin syft \
 && rm -f /tmp/tools/*

# Cosign: signs each pushed image and checks the signature.
ARG COSIGN_VERSION=3.0.5
RUN curl -fsSLO https://github.com/sigstore/cosign/releases/download/v${COSIGN_VERSION}/cosign-linux-amd64 \
 && curl -fsSLO https://github.com/sigstore/cosign/releases/download/v${COSIGN_VERSION}/cosign_checksums.txt \
 && sha256sum --check --ignore-missing cosign_checksums.txt \
 && install -m 0755 cosign-linux-amd64 /usr/local/bin/cosign \
 && rm -f /tmp/tools/*

# Kustomize: writes the new digests into deploy/overlays/dev (T3.1.2).
ARG KUSTOMIZE_VERSION=5.7.1
RUN curl -fsSLO https://github.com/kubernetes-sigs/kustomize/releases/download/kustomize%2Fv${KUSTOMIZE_VERSION}/kustomize_v${KUSTOMIZE_VERSION}_linux_amd64.tar.gz \
 && curl -fsSLO https://github.com/kubernetes-sigs/kustomize/releases/download/kustomize%2Fv${KUSTOMIZE_VERSION}/checksums.txt \
 && sha256sum --check --ignore-missing checksums.txt \
 && tar -xzf kustomize_v${KUSTOMIZE_VERSION}_linux_amd64.tar.gz -C /usr/local/bin kustomize \
 && rm -f /tmp/tools/*

# kubectl, the same version as k3s: waits for the DEV release, with read-only access (T3.1.2).
# Its checksum file holds only the hash, so the line for sha256sum is written here.
ARG KUBECTL_VERSION=1.34.13
RUN curl -fsSLO https://dl.k8s.io/release/v${KUBECTL_VERSION}/bin/linux/amd64/kubectl \
 && curl -fsSLO https://dl.k8s.io/release/v${KUBECTL_VERSION}/bin/linux/amd64/kubectl.sha256 \
 && echo "$(cat kubectl.sha256)  kubectl" | sha256sum --check \
 && install -m 0755 kubectl /usr/local/bin/kubectl \
 && rm -f /tmp/tools/*

WORKDIR /
USER jenkins

# Plugins at the versions listed in plugins.txt.
COPY plugins.txt /usr/share/jenkins/ref/plugins.txt
RUN jenkins-plugin-cli --plugin-file /usr/share/jenkins/ref/plugins.txt
