#!/usr/bin/env bash
# GC-19: read-only inventory of the GCP project as Markdown.
#
# Runs in .github/workflows/gcp-inventory.yml as the gc-inventory SA (WIF, no keys),
# or locally:  CLOUDSDK_ACTIVE_CONFIG_NAME=greencity scripts/gcp-inventory.sh greencity-devsecops
#
# The repository is public, so job summaries and artifacts are public too. The
# report therefore prints names, sizes, states and versions only: no IP
# addresses, no IAM members or e-mails, no billing account id, no secret values
# (the SA cannot read any). Each section degrades to "unavailable" on its own,
# e.g. while an API is disabled or the billing export has no table yet.
set -euo pipefail

PROJECT="${1:-${GCP_PROJECT_ID:-}}"
OUT="${OUT:-gcp-inventory.md}"
INCLUDE_COSTS="${INCLUDE_COSTS:-true}"
[ -n "$PROJECT" ] || { echo "usage: $0 <project-id> (or GCP_PROJECT_ID)" >&2; exit 2; }
command -v gcloud >/dev/null || { echo "missing: gcloud" >&2; exit 1; }

err="$(mktemp)"
trap 'rm -f "$err"' EXIT
: >"$OUT"

md() { printf '%s\n' "$@" >>"$OUT"; }

# section <title> <command...>: the command's stdout as a text block.
section() {
  local title="$1" out
  shift
  md "" "### ${title}" "" '```text'
  if out="$("$@" 2>"$err")"; then
    md "${out:-(none)}"
  else
    # First line of the error only (e.g. PERMISSION_DENIED / API not enabled).
    md "unavailable: $(head -n 1 "$err" | cut -c 1-200)"
  fi
  md '```'
}

assets_by_type() {
  gcloud asset search-all-resources --scope="projects/${PROJECT}" \
    --format='value(assetType)' | sort | uniq -c | sort -rn
}

assets_table() {
  gcloud asset search-all-resources --scope="projects/${PROJECT}" --limit=500 \
    --order-by='assetType' \
    --format='table(assetType.basename():label=TYPE,displayName:label=NAME,location,state)'
}

billing_enabled() {
  gcloud billing projects describe "$PROJECT" --format='value(billingEnabled)'
}

budgets() {
  local account
  account="$(gcloud billing projects describe "$PROJECT" --format='value(billingAccountName)')"
  account="${account#billingAccounts/}"
  [ -n "$account" ] || { echo "no billing account linked"; return 0; }
  gcloud billing budgets list --billing-account="$account" \
    --format='table(displayName,amount.specifiedAmount.units:label=AMOUNT,amount.specifiedAmount.currencyCode:label=CUR,budgetFilter.creditTypesTreatment:label=CREDITS,thresholdRules[].thresholdPercent.list():label=THRESHOLDS)'
}

# Standard Cloud Billing export (docs/gcp-inventory.md). The partition filter
# keeps each query to a few MB; maximum_bytes_billed is a hard stop.
bq_query() {
  bq --quiet --headless --format=pretty --project_id="$PROJECT" query \
    --nouse_legacy_sql --maximum_bytes_billed=500000000 "$1"
}

EXPORT_TABLE="\`${PROJECT}.billing_export.gcp_billing_export_v1_*\`"
RECENT="_PARTITIONTIME >= TIMESTAMP(DATE_SUB(CURRENT_DATE(), INTERVAL 45 DAY))"
CREDITS="IFNULL((SELECT SUM(c.amount) FROM UNNEST(credits) c), 0)"

costs_by_service() {
  bq_query "
    SELECT service.description AS service,
           ROUND(SUM(cost), 2) AS cost,
           ROUND(SUM(${CREDITS}), 2) AS credits,
           ROUND(SUM(cost) + SUM(${CREDITS}), 2) AS net,
           ANY_VALUE(currency) AS cur
    FROM ${EXPORT_TABLE}
    WHERE ${RECENT} AND invoice.month = FORMAT_DATE('%Y%m', CURRENT_DATE())
    GROUP BY service
    HAVING ABS(cost) >= 0.01
    ORDER BY cost DESC"
}

costs_by_day() {
  bq_query "
    SELECT DATE(usage_start_time) AS day,
           ROUND(SUM(cost), 2) AS cost,
           ROUND(SUM(cost) + SUM(${CREDITS}), 2) AS net
    FROM ${EXPORT_TABLE}
    WHERE ${RECENT} AND DATE(usage_start_time) >= DATE_SUB(CURRENT_DATE(), INTERVAL 14 DAY)
    GROUP BY day
    ORDER BY day DESC"
}

md "## GCP inventory: ${PROJECT}" "" \
  "Generated $(date -u '+%Y-%m-%d %H:%M UTC') by a read-only identity. No IPs, members or secret values."

section "Enabled APIs" gcloud services list --enabled --project="$PROJECT" --format='value(config.name)' --sort-by='config.name'
section "Resources by type (Cloud Asset Inventory)" assets_by_type
section "GKE clusters" gcloud container clusters list --project="$PROJECT" \
  --format='table(name,location,status,currentMasterVersion:label=VERSION,currentNodeCount:label=NODES,autopilot.enabled:label=AUTOPILOT,nodePools[].config.machineType.list():label=MACHINE)'
section "Compute instances" gcloud compute instances list --project="$PROJECT" \
  --format='table(name,zone.basename(),machineType.basename(),status,scheduling.provisioningModel:label=MODEL)'
section "Persistent disks" gcloud compute disks list --project="$PROJECT" \
  --format='table(name,location().basename():label=LOCATION,sizeGb,type.basename(),users.len():label=ATTACHED)'
section "Reserved addresses (addresses omitted)" gcloud compute addresses list --project="$PROJECT" \
  --format='table(name,region.basename():label=REGION,addressType,status)'
section "Cloud Routers / NAT" gcloud compute routers list --project="$PROJECT" \
  --format='table(name,region.basename(),network.basename(),nats[].name.list():label=NAT)'
section "Forwarding rules (load balancers, IPs omitted)" gcloud compute forwarding-rules list --project="$PROJECT" \
  --format='table(name,region.basename():label=REGION,loadBalancingScheme:label=SCHEME,IPProtocol,portRange)'
section "Cloud SQL" gcloud sql instances list --project="$PROJECT" \
  --format='table(name,databaseVersion,settings.tier,region,state,settings.ipConfiguration.ipv4Enabled:label=PUBLIC_IP,settings.availabilityType:label=HA,settings.dataDiskSizeGb:label=DISK_GB)'
section "Buckets" gcloud storage buckets list --project="$PROJECT" \
  --format='table(name,location,default_storage_class,public_access_prevention,uniform_bucket_level_access,versioning_enabled)'
section "All resources (Artifact Registry, KMS, secrets metadata, ...)" assets_table
section "Billing enabled" billing_enabled
section "Budgets" budgets

if [ "$INCLUDE_COSTS" = "true" ]; then
  if command -v bq >/dev/null; then
    section "Cost this month by service (billing export)" costs_by_service
    section "Cost by day, last 14 days (billing export)" costs_by_day
  else
    md "" "_bq not installed, costs skipped._"
  fi
fi

if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  cat "$OUT" >>"$GITHUB_STEP_SUMMARY"
fi
echo "wrote ${OUT}"
