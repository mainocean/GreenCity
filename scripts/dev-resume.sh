#!/usr/bin/env bash
# GC-20: wakes dev up after scripts/dev-pause.sh:
#   1. Cloud SQL activation policy ALWAYS (the app needs the database first);
#   2. node pool "default" -> 2 nodes (or the number given as $1);
#   3. waits for the nodes, the Argo CD controller, every auto-synced Argo CD
#      application (greencity-prod syncs by hand, it is skipped) and the
#      GreenCity rollout. Application statuses survive the pause unchanged,
#      so they are read only after the controller runs again;
#   4. waits until GreenCity answers over HTTPS and prints the addresses.
# Usage: scripts/dev-resume.sh [nodes]
set -euo pipefail

CLUSTER=gc-dev
ZONE=europe-central2-a
POOL=default
SQL=gc-dev-pg
GATEWAY_IP_NAME=gc-dev-gateway
NODES="${1:-2}"
export CLOUDSDK_ACTIVE_CONFIG_NAME=greencity

for bin in gcloud kubectl python3 curl; do
  command -v "$bin" >/dev/null || { echo "missing: $bin" >&2; exit 1; }
done

echo "== 1/4 Cloud SQL $SQL -> running"
gcloud sql instances patch "$SQL" --activation-policy ALWAYS --quiet
until [ "$(gcloud sql instances describe "$SQL" --format='value(state)')" = RUNNABLE ]; do
  echo "waiting for Cloud SQL"; sleep 10
done

echo "== 2/4 node pool $POOL -> $NODES nodes"
gcloud container clusters resize "$CLUSTER" --node-pool "$POOL" \
  --num-nodes "$NODES" --location "$ZONE" --quiet

echo "== 3/4 nodes and Argo CD"
gcloud container clusters get-credentials "$CLUSTER" --location "$ZONE" --dns-endpoint
until [ "$(kubectl get nodes --no-headers 2>/dev/null | grep -c ' Ready ')" -ge "$NODES" ]; do
  echo "waiting for $NODES Ready nodes"; sleep 10
done
kubectl get nodes
kubectl -n argocd rollout status statefulset/argocd-application-controller --timeout=10m
sleep 30 # one reconcile, so the statuses below are fresh, not from before the pause

# Name and state of every Application with automated sync that is not yet
# Synced/Healthy; empty output means everything is up.
not_ready() {
  kubectl -n argocd get applications -o json | python3 -c '
import json, sys
for a in json.load(sys.stdin)["items"]:
    if "automated" not in (a["spec"].get("syncPolicy") or {}):
        continue
    st = a.get("status", {})
    sync = st.get("sync", {}).get("status", "?")
    health = st.get("health", {}).get("status", "?")
    if (sync, health) != ("Synced", "Healthy"):
        print(a["metadata"]["name"] + "=" + sync + "/" + health)
'
}
left="unknown"
for _ in $(seq 1 60); do # up to 20 minutes
  left="$(not_ready 2>/dev/null || echo 'argocd-not-reachable')"
  [ -z "$left" ] && break
  echo "waiting for Argo CD: $(echo "$left" | tr '\n' ' ')"
  sleep 20
done
[ -z "$left" ] || echo "WARNING: still not ready after 20 min: $(echo "$left" | tr '\n' ' ')" >&2
kubectl -n greencity-dev rollout status deployment/greencity --timeout=15m

echo "== 4/4 addresses"
ip="$(gcloud compute addresses describe "$GATEWAY_IP_NAME" --global --format='value(address)')"
app="greencity.${ip//./-}.sslip.io"
code=000
for _ in $(seq 1 30); do # the load balancer needs a few minutes for new backends
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 20 "https://$app/" || true)"
  case "$code" in 2??|3??) break ;; esac
  echo "waiting for https://$app (HTTP $code)"; sleep 20
done
echo "GreenCity: https://$app  (HTTP $code)"
echo "Argo CD is not public (docs/gitops.md):"
echo "  kubectl -n argocd port-forward svc/argocd-server 8081:443  ->  https://localhost:8081"
