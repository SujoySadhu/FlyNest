#!/usr/bin/env bash
# Prepare a FlyNest cluster: ECR login for the kubelet, k3s, Argo CD Core,
# the app secrets and the root Argo CD app. The same script runs in DEV and PROD.
# In DEV it also gives Jenkins read-only access (step 10).
# In PROD it also installs the CloudWatch agent for memory and disk (step 11).
# Usage (as root):  bootstrap.sh <dev|prod>
# Secrets (ADR-0008):
#   DEV   the Vagrantfile copies them into /etc/flynest before this script runs.
#   PROD  this script reads them from Parameter Store with the server's own role.
# Safe to run again: each step checks what is already there and only changes what is missing.
set -euo pipefail

ENVIRONMENT="${1:?usage: bootstrap.sh <dev|prod>}"
K3S_VERSION="v1.34.13+k3s1"   # pinned: DEV and PROD always run the same Kubernetes (ADR-0002)
ARGOCD_VERSION="v3.4.16"      # pinned Argo CD Core release (ADR-0006)
# Kubelet plugin that logs in to ECR (official cloud-provider-aws build), pinned with its checksum.
ECR_PROVIDER_VERSION="v1.34.4"
ECR_PROVIDER_SHA256="6429ec3749aecf93b7c79ee016ef69f468bc79ee8fb33fecb7b4d67841e8004f"
REPO_URL="git@github.com:SujoySadhu/FlyNest.git"
SECRETS_DIR="/etc/flynest/secrets"
PROVIDER_DIR="/usr/local/lib/flynest/credential-providers"
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
export PATH="$PATH:/snap/bin"   # the AWS CLI on PROD is a snap

log() { echo "=== $*"; }

# Steps that download from the internet are tried up to 5 times, 15 seconds apart,
# so a short network or GitHub hiccup does not stop the whole setup.
retry() {
  local attempt
  for attempt in 1 2 3 4 5; do
    if "$@"; then
      return 0
    fi
    echo "Attempt $attempt failed: $*" >&2
    sleep 15
  done
  echo "Giving up after 5 attempts: $*" >&2
  return 1
}

case "$ENVIRONMENT" in
  dev | prod) ;;
  *) echo "Environment must be dev or prod" >&2; exit 1 ;;
esac
[ "$(id -u)" -eq 0 ] || { echo "Run as root (sudo)" >&2; exit 1; }

# 1. ECR login for the kubelet (ADR-0006). The plugin gets a fresh ECR token whenever
#    an image is pulled, so no registry password is stored anywhere.
#    PROD: AWS credentials come from the server's role. DEV: from /etc/flynest/aws-credentials,
#    the key of a pull-only user, copied there by the Vagrantfile.
if ! echo "$ECR_PROVIDER_SHA256  $PROVIDER_DIR/ecr-credential-provider" | sha256sum -c --status 2>/dev/null; then
  log "Installing ecr-credential-provider $ECR_PROVIDER_VERSION"
  retry curl -sfL -o /tmp/ecr-credential-provider \
    "https://storage.googleapis.com/k8s-staging-provider-aws/releases/${ECR_PROVIDER_VERSION}/linux/amd64/ecr-credential-provider-linux-amd64"
  echo "$ECR_PROVIDER_SHA256  /tmp/ecr-credential-provider" | sha256sum -c -
  install -D -m 0755 /tmp/ecr-credential-provider "$PROVIDER_DIR/ecr-credential-provider"
  rm /tmp/ecr-credential-provider
fi

# k3s reads these three files only when it starts, so it must restart
# whenever they change. A checksum of all, before and after writing, tells us.
log "Writing the kubelet image credential settings"
mkdir -p /etc/flynest /etc/rancher/k3s/config.yaml.d
PROVIDER_CONFIG=/etc/flynest/image-credential-providers.yaml
KUBELET_ARGS_FILE=/etc/rancher/k3s/config.yaml.d/10-flynest-ecr.yaml
K3S_ENV_FILE=/etc/default/k3s   # settings the k3s service reads when it starts
# On a new server the files do not exist yet: "|| true" stops "set -e" from ending the script.
before=$(cat "$PROVIDER_CONFIG" "$KUBELET_ARGS_FILE" "$K3S_ENV_FILE" 2>/dev/null | sha256sum || true)
cat > "$PROVIDER_CONFIG" <<'EOF'
apiVersion: kubelet.config.k8s.io/v1
kind: CredentialProviderConfig
providers:
  - name: ecr-credential-provider
    matchImages:
      - "*.dkr.ecr.*.amazonaws.com"
    defaultCacheDuration: "6h"
    apiVersion: credentialprovider.kubelet.k8s.io/v1
EOF
if [ -f /etc/flynest/aws-credentials ]; then
  cat >> "$PROVIDER_CONFIG" <<'EOF'
    env:
      - name: AWS_SHARED_CREDENTIALS_FILE
        value: /etc/flynest/aws-credentials
EOF
fi

# k3s reads every file in config.yaml.d and passes these settings to its kubelet.
cat > "$KUBELET_ARGS_FILE" <<EOF
kubelet-arg:
  - "image-credential-provider-config=$PROVIDER_CONFIG"
  - "image-credential-provider-bin-dir=$PROVIDER_DIR"
EOF
# k3s kept 1.5 GB of the server's 4 GB after the KEDA install (PROD, 23 Dec), most of it no longer
# needed. This makes it give memory back when it comes near 1000 MB; it never stops k3s.
echo "GOMEMLIMIT=1000MiB" > "$K3S_ENV_FILE"
after=$(cat "$PROVIDER_CONFIG" "$KUBELET_ARGS_FILE" "$K3S_ENV_FILE" | sha256sum)
restart_k3s=false
[ "$before" = "$after" ] || restart_k3s=true

# 2. k3s at the pinned version. Skipped when that exact version is already installed.
installed=$(k3s --version 2>/dev/null | awk 'NR==1 {print $3}' || true)
if [ "$installed" = "$K3S_VERSION" ]; then
  log "k3s $K3S_VERSION already installed"
  if [ "$restart_k3s" = true ]; then
    log "Restarting k3s: its settings changed"
    systemctl restart k3s
  fi
else
  log "Installing k3s $K3S_VERSION"
  retry curl -sfL -o /tmp/k3s-install.sh https://get.k3s.io
  retry env INSTALL_K3S_VERSION="$K3S_VERSION" sh /tmp/k3s-install.sh server \
    --write-kubeconfig-mode 0600 \
    --node-label "flynest/environment=$ENVIRONMENT"
  rm /tmp/k3s-install.sh
fi

# 3. Wait until Kubernetes answers and the node is Ready.
# The API can answer before the node has registered itself. "kubectl wait ... --all" then
# finds nothing and fails ("no matching resources found"), so first wait until a node exists.
log "Waiting for the node to be Ready"
until [ -n "$(kubectl get nodes -o name 2>/dev/null)" ]; do sleep 2; done
kubectl wait --for=condition=Ready node --all --timeout=180s

# 4. Argo CD Core (no UI or API server). "apply" only changes what differs, so a second run is safe.
log "Installing Argo CD Core $ARGOCD_VERSION"
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
retry curl -sfL -o /tmp/argocd-core-install.yaml \
  "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/core-install.yaml"
retry kubectl apply -n argocd --server-side --force-conflicts -f /tmp/argocd-core-install.yaml
rm /tmp/argocd-core-install.yaml

# Our Kustomize base reads files outside its own folder (db/init and the services' migrations),
# so Argo CD must allow that. It is our own repository, so this is safe.
kubectl -n argocd patch configmap argocd-cm --type merge \
  -p '{"data":{"kustomize.buildOptions":"--load-restrictor LoadRestrictionsNone"}}'

log "Waiting for Argo CD to be ready"
# Up to 10 minutes each: on a slow network the first image download alone can take 5 minutes.
kubectl -n argocd rollout status statefulset/argocd-application-controller --timeout=600s
kubectl -n argocd rollout status deployment/argocd-repo-server --timeout=600s

# 5. PROD only: read the secrets from Parameter Store into /etc/flynest/secrets (root only).
# The value is read into a variable first, then written to the file. Writing the AWS CLI
# snap's output straight into a file left the file empty, with no error.
# An empty value stops the script, so a missing secret can never go unnoticed.
fetch_parameter() {
  local value
  value=$(aws ssm get-parameter --region us-east-1 --with-decryption \
    --name "/trainee-30259/flynest/prod/$1" \
    --query Parameter.Value --output text)
  if [ -z "$value" ]; then
    echo "Parameter $1 is empty" >&2
    exit 1
  fi
  printf '%s\n' "$value" > "$SECRETS_DIR/$2"
}
if [ "$ENVIRONMENT" = prod ]; then
  if ! command -v aws >/dev/null; then
    log "Installing the AWS CLI"
    snap wait system seed.loaded
    snap install aws-cli --classic
  fi
  log "Reading the secrets from Parameter Store"
  install -d -m 0700 "$SECRETS_DIR"
  fetch_parameter app-env app.env
  fetch_parameter jwt-private-key jwt-private.pem
  fetch_parameter argocd-deploy-key argocd-deploy-key
  chmod 0600 "$SECRETS_DIR"/*
fi

# 6. Kubernetes secrets: the app settings, the JWT signing key, and the read-only
#    deploy key Argo CD uses to read this repository. They never go into Git.
log "Creating the Kubernetes secrets"
kubectl create namespace flynest --dry-run=client -o yaml | kubectl apply -f -
# Kubernetes refuses any pod in this namespace that could run as root or keep extra rights
# (Pod Security Standard "restricted", T4.2.1). It checks new pods only.
kubectl label namespace flynest pod-security.kubernetes.io/enforce=restricted --overwrite
kubectl -n flynest create secret generic flynest-env \
  --from-env-file="$SECRETS_DIR/app.env" --dry-run=client -o yaml | kubectl apply -f -
kubectl -n flynest create secret generic flynest-jwt \
  --from-file=jwt-private.pem="$SECRETS_DIR/jwt-private.pem" --dry-run=client -o yaml | kubectl apply -f -
kubectl -n argocd create secret generic flynest-repo \
  --from-literal=type=git \
  --from-literal=url="$REPO_URL" \
  --from-file=sshPrivateKey="$SECRETS_DIR/argocd-deploy-key" \
  --dry-run=client -o yaml |
  kubectl label --local -f - argocd.argoproj.io/secret-type=repository -o yaml |
  kubectl apply -f -

# 7. The Argo CD project. Argo CD Core has no API server, and it is the API server that
#    normally creates the "default" project, so we create it ourselves. It only allows
#    this repository, this cluster, and no cluster-wide objects (namespaced ones only).
log "Creating the default Argo CD project"
kubectl apply -f - <<EOF
apiVersion: argoproj.io/v1alpha1
kind: AppProject
metadata:
  name: default
  namespace: argocd
spec:
  description: FlyNest apps, from the FlyNest repository only
  sourceRepos:
    - $REPO_URL
  destinations:
    - server: https://kubernetes.default.svc
      namespace: "*"
EOF

# 8. The root app (app-of-apps): Argo CD watches deploy/argocd/<environment> in Git,
#    and the apps listed there deploy everything else. DEV follows main. PROD follows
#    release/prod, which moves only after my approval in Jenkins (ADR-0021, Runbook 9.7).
if [ "$ENVIRONMENT" = prod ]; then
  GIT_BRANCH="release/prod"
else
  GIT_BRANCH="main"
fi
log "Creating the root Argo CD app (branch $GIT_BRANCH)"
kubectl apply -f - <<EOF
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: root
  namespace: argocd
spec:
  project: default
  source:
    repoURL: $REPO_URL
    targetRevision: $GIT_BRANCH
    path: deploy/argocd/$ENVIRONMENT
  destination:
    server: https://kubernetes.default.svc
    namespace: argocd
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
EOF

# 9. Nothing extra for PROD: since T3.1.3 its app syncs by itself (deploy/argocd/prod/flynest.yaml),
#    so a brand-new server deploys the last approved release at once: release/prod changes only
#    after my approval in Jenkins (the flynest-promote-prod job, Runbook 9.7).

# On one fresh DEV build the root app stayed "Unknown" with no error until a hard refresh.
# Asking for one here costs nothing and makes the first sync start at once.
kubectl annotate application root -n argocd argocd.argoproj.io/refresh=hard --overwrite

# 10. DEV only: read-only access for Jenkins (T3.1.2). Jenkins waits for Argo CD to deploy a
#     release and checks the digests; it never changes the cluster. The kubeconfig goes to the
#     git-ignored secrets/jenkins folder (shared with the ops VM), where Jenkins reads it.
#     PROD gets no such access.
dev_jenkins_reader() {
  local token="" tries=0 ca_file kubeconfig_file
  kubectl apply -f /vagrant/infra/k8s/jenkins-dev-reader.yaml
  # Kubernetes fills in the token a moment after the Secret is created.
  until [ -n "$token" ] || [ "$tries" -ge 30 ]; do
    token=$(kubectl -n flynest get secret jenkins-reader-token -o jsonpath='{.data.token}' 2>/dev/null | base64 -d || true)
    tries=$((tries + 1))
    [ -n "$token" ] || sleep 2
  done
  [ -n "$token" ] || { echo "No token for jenkins-reader" >&2; exit 1; }

  ca_file=$(mktemp)
  kubeconfig_file=$(mktemp)
  kubectl -n flynest get secret jenkins-reader-token -o jsonpath='{.data.ca\.crt}' | base64 -d > "$ca_file"
  # The address the ops VM uses to reach DEV over the laptop-only network.
  kubectl config --kubeconfig="$kubeconfig_file" set-cluster flynest-dev \
    --server=https://192.168.56.10:6443 --certificate-authority="$ca_file" --embed-certs=true
  kubectl config --kubeconfig="$kubeconfig_file" set-credentials jenkins-reader --token="$token"
  kubectl config --kubeconfig="$kubeconfig_file" set-context flynest-dev \
    --cluster=flynest-dev --user=jenkins-reader --namespace=flynest
  kubectl config --kubeconfig="$kubeconfig_file" use-context flynest-dev
  cp "$kubeconfig_file" /vagrant/secrets/jenkins/dev-kubeconfig
  rm -f "$ca_file" "$kubeconfig_file"
  log "Jenkins read-only access to DEV written to secrets/jenkins/dev-kubeconfig"
}

if [ "$ENVIRONMENT" = dev ]; then
  dev_jenkins_reader
fi

# 11. PROD only: the CloudWatch agent (T3.2.3, ADR-0015). It sends the server's memory and disk use
#     to CloudWatch every minute (namespace FlyNest), for the alarms memory-high and disk-high
#     (infra/terraform/prod/cloudwatch-alarms.tf). It signs in with the server's own role.
CLOUDWATCH_AGENT_VERSION="1.300075.0b2061"   # pinned agent release
install_cloudwatch_agent() {
  if ! dpkg -s amazon-cloudwatch-agent >/dev/null 2>&1; then
    log "Installing the CloudWatch agent $CLOUDWATCH_AGENT_VERSION"
    retry curl -sfL -o /tmp/amazon-cloudwatch-agent.deb \
      "https://amazoncloudwatch-agent.s3.amazonaws.com/ubuntu/amd64/$CLOUDWATCH_AGENT_VERSION/amazon-cloudwatch-agent.deb"
    dpkg -i /tmp/amazon-cloudwatch-agent.deb
    rm -f /tmp/amazon-cloudwatch-agent.deb
  fi
  log "Configuring the CloudWatch agent (memory and disk)"
  cat > /opt/aws/amazon-cloudwatch-agent/etc/flynest.json <<'AGENT'
{
  "agent": { "metrics_collection_interval": 60, "run_as_user": "cwagent" },
  "metrics": {
    "namespace": "FlyNest",
    "append_dimensions": { "InstanceId": "${aws:InstanceId}" },
    "metrics_collected": {
      "mem": { "measurement": ["mem_used_percent"] },
      "disk": { "measurement": ["used_percent"], "resources": ["/"], "drop_device": true }
    }
  }
}
AGENT
  # Loads the file above and (re)starts the agent; it also starts after every reboot.
  /opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl -a fetch-config -m ec2 \
    -c file:/opt/aws/amazon-cloudwatch-agent/etc/flynest.json -s
}

if [ "$ENVIRONMENT" = prod ]; then
  install_cloudwatch_agent
fi

log "Cluster ready ($ENVIRONMENT)"
kubectl get nodes -o wide
