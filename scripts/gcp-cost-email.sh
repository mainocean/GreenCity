#!/usr/bin/env bash
# GC-19: short daily cost summary from the Cloud Billing export, as plain text.
#
# Print it (locally, with your own rights):
#   CLOUDSDK_ACTIVE_CONFIG_NAME=greencity scripts/gcp-cost-email.sh greencity-devsecops
# Send it (.github/workflows/gcp-inventory.yml, after the inventory step):
#   SEND=true SMTP_USER=... SMTP_PASSWORD=... MAIL_TO=... scripts/gcp-cost-email.sh
#
# The repository and its workflow logs are public: in SEND mode nothing but
# "sent" or "skipped" goes to stdout. The addresses and the password come from
# GitHub Secrets and are passed to curl through a 0600 netrc file, never argv.
set -euo pipefail

PROJECT="${1:-${GCP_PROJECT_ID:-}}"
SEND="${SEND:-false}"
TRIAL_CREDIT="${TRIAL_CREDIT:-300}" # USD the free trial started with
TZ_NAME="Europe/Kyiv"
[ -n "$PROJECT" ] || { echo "usage: $0 <project-id> (or GCP_PROJECT_ID)" >&2; exit 2; }
command -v bq >/dev/null || { echo "missing: bq" >&2; exit 1; }

if [ "$SEND" = "true" ] && { [ -z "${SMTP_USER:-}" ] || [ -z "${SMTP_PASSWORD:-}" ] || [ -z "${MAIL_TO:-}" ]; }; then
  echo "skipped: COST_EMAIL_* secrets are not set"
  exit 0
fi

# Google shows app passwords as "abcd efgh ijkl mnop"; netrc splits on spaces.
SMTP_PASSWORD="${SMTP_PASSWORD:-}"
SMTP_PASSWORD="${SMTP_PASSWORD// /}"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Same table, partition filter and byte cap as scripts/gcp-inventory.sh.
# bq prints its errors to stdout, so on failure stdout and stderr together
# become the one-line error on stderr; on success the CSV header is dropped.
# stderr is kept out of the CSV: on the runner bq's Python prints a
# RequestsDependencyWarning there, and once merged it was parsed as the first
# row, putting "warnings.warn(...)" in place of yesterday's cost.
bq_csv() {
  local out
  if ! out="$(bq --quiet --headless --format=csv --project_id="$PROJECT" query \
    --nouse_legacy_sql --maximum_bytes_billed=500000000 "$1" 2>"$tmp/bq-stderr")"; then
    printf '%s\n%s\n' "$out" "$(cat "$tmp/bq-stderr")" | tr -s '\n' ' ' >&2
    return 1
  fi
  printf '%s\n' "$out" | tail -n +2
}
EXPORT_TABLE="\`${PROJECT}.billing_export.gcp_billing_export_v1_*\`"
RECENT="_PARTITIONTIME >= TIMESTAMP(DATE_SUB(CURRENT_DATE(), INTERVAL 45 DAY))"
CREDITS="IFNULL((SELECT SUM(c.amount) FROM UNNEST(credits) c), 0)"
DAY="DATE(usage_start_time, '${TZ_NAME}')"
YESTERDAY="DATE_SUB(CURRENT_DATE('${TZ_NAME}'), INTERVAL 1 DAY)"
THIS_MONTH="FORMAT_DATE('%Y%m', CURRENT_DATE('${TZ_NAME}'))"

# Whole billing account: the trial credit is shared by every linked project.
summary_sql="
  SELECT
    FORMAT('%.2f', SUM(IF(${DAY} = ${YESTERDAY}, cost, 0))),
    FORMAT('%.2f', SUM(IF(${DAY} = ${YESTERDAY}, cost + ${CREDITS}, 0))),
    FORMAT('%.2f', SUM(IF(invoice.month = ${THIS_MONTH}, cost, 0))),
    FORMAT('%.2f', SUM(IF(invoice.month = ${THIS_MONTH}, cost + ${CREDITS}, 0))),
    FORMAT('%.2f', -SUM(${CREDITS})),
    IFNULL(ANY_VALUE(currency), 'USD'),
    IFNULL(FORMAT_TIMESTAMP('%Y-%m-%d %H:%M', MAX(export_time), '${TZ_NAME}'), 'n/a'),
    IFNULL(FORMAT_DATE('%Y-%m-%d', MIN(${DAY})), 'n/a')
  FROM ${EXPORT_TABLE}"

services_sql="
  SELECT REPLACE(service.description, ',', ' '), ROUND(SUM(cost), 2) AS c
  FROM ${EXPORT_TABLE}
  WHERE ${RECENT} AND invoice.month = ${THIS_MONTH}
  GROUP BY 1 HAVING c >= 0.01 ORDER BY c DESC LIMIT 8"

days_sql="
  SELECT FORMAT_DATE('%a %d.%m', d), ROUND(SUM(cost), 2), ROUND(SUM(net), 2)
  FROM (
    SELECT ${DAY} AS d, cost, cost + ${CREDITS} AS net
    FROM ${EXPORT_TABLE}
    WHERE ${RECENT} AND ${DAY} >= DATE_SUB(CURRENT_DATE('${TZ_NAME}'), INTERVAL 7 DAY)
  )
  GROUP BY d ORDER BY d DESC"

# section <sql> <awk format>: rows of a query, or one "unavailable" line.
section() {
  local rows
  if rows="$(bq_csv "$1" 2>"$tmp/err")"; then
    printf '%s\n' "${rows:-(none)}" | awk -F, "$2"
  else
    echo "  unavailable: $(cut -c 1-200 "$tmp/err")"
  fi
}

body="$tmp/body.txt"
today="$(TZ="$TZ_NAME" date '+%Y-%m-%d')"

if ! summary="$(bq_csv "$summary_sql" 2>"$tmp/err")" || [ -z "$summary" ]; then
  subject="GreenCity GCP cost ${today}: billing export unavailable"
  {
    echo "The billing export could not be read, so there are no numbers today."
    echo
    echo "bq said: $(cut -c 1-400 "$tmp/err")"
    echo
    echo "Until the export is on (docs/gcp-inventory.md), see the console:"
    echo "https://console.cloud.google.com/billing/reports?project=${PROJECT}"
  } >"$body"
else
  IFS=, read -r y_cost y_net m_cost m_net credits_used cur last_export first_day <<<"$summary"
  left="$(awk -v t="$TRIAL_CREDIT" -v u="$credits_used" 'BEGIN { printf "%.2f", t - u }')"
  subject="GreenCity GCP cost ${today}: yesterday ${y_cost} ${cur}, month ${m_cost} ${cur}"
  {
    echo "GreenCity, Google Cloud cost (whole billing account, ${cur})"
    echo
    printf '%-26s %10s %10s\n' "" "cost" "you pay"
    printf '%-26s %10s %10s\n' "Yesterday" "$y_cost" "$y_net"
    printf '%-26s %10s %10s\n' "This month" "$m_cost" "$m_net"
    echo
    echo "\"You pay\" is cost minus credits; on the free trial it stays at 0."
    echo "Trial credit used since ${first_day}: ${credits_used}; left about ${left} of ${TRIAL_CREDIT}."
    echo "(The export starts on the day it was enabled; the console shows the exact credit.)"
    echo
    echo "This month by service:"
    section "$services_sql" '{ printf "  %-40s %8.2f\n", $1, $2 }'
    echo
    echo "Last 7 days (cost / you pay):"
    section "$days_sql" '{ printf "  %-12s %8.2f %8.2f\n", $1, $2, $3 }'
    echo
    echo "Data exported up to ${last_export} Kyiv time; Google adds usage with a delay of up to a day."
    echo "Console: https://console.cloud.google.com/billing/reports?project=${PROJECT}"
  } >"$body"
fi

if [ "$SEND" != "true" ]; then
  echo "Subject: ${subject}"
  echo
  cat "$body"
  exit 0
fi

# RFC 2047 subject, 8-bit UTF-8 body.
b64_subject="$(printf '%s' "$subject" | base64 -w0)"
{
  printf 'From: GreenCity cost report <%s>\r\n' "$SMTP_USER"
  printf 'To: <%s>\r\n' "$MAIL_TO"
  printf 'Subject: =?UTF-8?B?%s?=\r\n' "$b64_subject"
  printf 'Date: %s\r\n' "$(date -R)"
  printf 'MIME-Version: 1.0\r\nContent-Type: text/plain; charset=UTF-8\r\nContent-Transfer-Encoding: 8bit\r\n\r\n'
  sed 's/$/\r/' "$body"
} >"$tmp/mail.eml"

umask 077
printf 'machine smtp.gmail.com login %s password %s\n' "$SMTP_USER" "$SMTP_PASSWORD" >"$tmp/netrc"
curl --silent --show-error --ssl-reqd --url "smtps://smtp.gmail.com:465" \
  --netrc-file "$tmp/netrc" --mail-from "$SMTP_USER" --mail-rcpt "$MAIL_TO" \
  --upload-file "$tmp/mail.eml"
echo "sent"
