#!/usr/bin/env bash
# Tears the dev environment down. Only for the end of the course or a long break.
#   1. stops the Argo CD controller so it cannot recreate what we delete;
#   2. deletes all Gateways and waits until GKE removes the load balancer it
#      created (Tofu does not manage it; a leftover one blocks deleting the VPC);
#   3. lifts deletion protection on GKE and Cloud SQL, then runs tofu destroy.
# Deletes the database and the Secret Manager secrets: values added by hand
# (JWT key, mail, OpenAI) must be added again after the next dev-up.sh.
# The state bucket and the KMS key (infra/bootstrap) stay.
set -euo pipefail

ENV_DIR=infra/envs/dev
export CLOUDSDK_ACTIVE_CONFIG_NAME=greencity

cd "$(git rev-parse --show-toplevel)"
echo "This DELETES the dev cluster, the database and all gc-dev-* secrets."
read -rp "Type the environment name (dev) to continue: " answer
[ "$answer" = "dev" ] || { echo "aborted"; exit 1; }

GOOGLE_OAUTH_ACCESS_TOKEN="$(gcloud auth print-access-token)"
export GOOGLE_OAUTH_ACCESS_TOKEN

echo "== 1/3 stop Argo CD"
if kubectl get ns argocd >/dev/null 2>&1; then
  kubectl -n argocd scale statefulset argocd-application-controller --replicas=0
fi

echo "== 2/3 delete Gateways (load balancer)"
kubectl delete gateways.gateway.networking.k8s.io --all -A --wait=true || true
for _ in $(seq 1 30); do
  left="$(gcloud compute forwarding-rules list --global --filter='name~^gkegw' --format='value(name)')"
  [ -z "$left" ] && break
  echo "waiting for GKE to delete: $left"
  sleep 20
done
[ -z "${left:-}" ] || { echo "load balancer still there, check Console" >&2; exit 1; }

echo "== 3/3 tofu destroy"
tofu -chdir="$ENV_DIR" init -input=false
# Tofu shows the plan and asks for "yes" itself: expect only deletion_protection changes.
tofu -chdir="$ENV_DIR" apply -input=false -var deletion_protection=false
tofu -chdir="$ENV_DIR" destroy -input=false
