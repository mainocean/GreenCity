#!/usr/bin/env bash
# GC-20: puts dev to sleep without deleting anything:
#   1. node pool "default" -> 0 nodes (every pod stops, the cluster stays);
#   2. Cloud SQL activation policy NEVER (the instance stops, disk and data stay).
# Still billed while paused (~$1/day): the load balancer rule, the static IPs,
# Cloud NAT and the SQL disk. Secrets, the certificate and the sslip.io
# hostname stay as they are, so dev-resume.sh brings back the same address.
# Tofu ignores both switches (lifecycle ignore_changes), so `tofu apply`
# on a paused stand does not wake it up.
# Wake up: scripts/dev-resume.sh. Delete everything: scripts/dev-down.sh.
set -euo pipefail

CLUSTER=gc-dev
ZONE=europe-central2-a
POOL=default
SQL=gc-dev-pg
export CLOUDSDK_ACTIVE_CONFIG_NAME=greencity

command -v gcloud >/dev/null || { echo "missing: gcloud" >&2; exit 1; }

echo "== 1/2 node pool $POOL -> 0 nodes"
gcloud container clusters resize "$CLUSTER" --node-pool "$POOL" \
  --num-nodes 0 --location "$ZONE" --quiet

echo "== 2/2 Cloud SQL $SQL -> stopped"
gcloud sql instances patch "$SQL" --activation-policy NEVER --quiet

echo
echo "Paused. Expect 0 nodes and STOPPED / NEVER:"
gcloud container clusters describe "$CLUSTER" --location "$ZONE" \
  --format='value(name,currentNodeCount)'
gcloud sql instances describe "$SQL" --format='value(name,state,settings.activationPolicy)'
