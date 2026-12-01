#!/usr/bin/env bash
# Brings the dev environment up:
#   1. tofu init + plan for infra/envs/dev, then apply after you type "yes";
#   2. kubectl credentials for the cluster (DNS endpoint, no public IP);
#   3. Argo CD from the pinned Helm chart, then the app-of-apps from git.
# Everything after that (ESO, Kyverno, Reloader, the app) Argo CD deploys itself.
# Safe to re-run: apply only changes what drifted, helm upgrade --install is idempotent.
# Uses the dedicated gcloud configuration "greencity"; the default one is untouched.
set -euo pipefail

ENV_DIR=infra/envs/dev
ARGOCD_CHART_VERSION=10.18.0
export CLOUDSDK_ACTIVE_CONFIG_NAME=greencity

cd "$(git rev-parse --show-toplevel)"
for bin in tofu gcloud kubectl helm; do
  command -v "$bin" >/dev/null || { echo "missing: $bin" >&2; exit 1; }
done
[ -f "$ENV_DIR/terraform.tfvars" ] || {
  echo "missing $ENV_DIR/terraform.tfvars (copy terraform.tfvars.example)" >&2; exit 1; }

echo "== 1/3 OpenTofu"
# Short-lived token from the greencity configuration instead of ADC (~1 h).
GOOGLE_OAUTH_ACCESS_TOKEN="$(gcloud auth print-access-token)"
export GOOGLE_OAUTH_ACCESS_TOKEN
tofu -chdir="$ENV_DIR" init -input=false
tofu -chdir="$ENV_DIR" plan -input=false -out=tfplan
read -rp "Apply this plan? Type yes: " answer
[ "$answer" = "yes" ] || { echo "aborted, nothing applied"; rm -f "$ENV_DIR/tfplan"; exit 1; }
tofu -chdir="$ENV_DIR" apply -input=false tfplan
rm -f "$ENV_DIR/tfplan"

cluster="$(tofu -chdir="$ENV_DIR" output -raw gke_cluster)"
location="$(tofu -chdir="$ENV_DIR" output -raw gke_location)"

echo "== 2/3 cluster credentials"
gcloud container clusters get-credentials "$cluster" --location "$location" --dns-endpoint
kubectl get nodes

echo "== 3/3 Argo CD"
helm repo add argo https://argoproj.github.io/argo-helm >/dev/null 2>&1 || true
helm repo update argo >/dev/null
helm upgrade --install argocd argo/argo-cd -n argocd --create-namespace \
  --version "$ARGOCD_CHART_VERSION" -f deploy/argocd/install/values.yaml --wait
kubectl apply -f deploy/argocd/projects/
kubectl apply -f deploy/argocd/root.yaml

echo
echo "Done. Gateway IP and hostnames:"
tofu -chdir="$ENV_DIR" output gateway_ip
tofu -chdir="$ENV_DIR" output dev_hostnames
echo "Watch the rollout: kubectl -n argocd get applications"
