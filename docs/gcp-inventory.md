# Read-only GCP inventory (GC-19)

A daily (and on-demand) snapshot of what runs in the project and what it costs,
produced by GitHub Actions without any stored key. It lets anyone working on the
repository, including an AI assistant in the cloud, see the real state of the
project without the owner's laptop and without write access to anything.

```mermaid
flowchart LR
  W[gcp-inventory.yml<br/>develop, dispatch or schedule] -- GitHub OIDC --> P[WIF pool github-readonly<br/>provider github]
  P -- impersonate --> SA[gc-inventory SA<br/>viewer roles only]
  SA --> APIs[Asset Inventory, Compute, GKE,<br/>Cloud SQL, Storage, Billing]
  SA -- dataViewer + jobUser --> BQ[(BigQuery billing_export<br/>EU)]
  CB[Cloud Billing export] --> BQ
  W --> R[Job summary + artifact<br/>gcp-inventory, 3 days]
```

## What is where

| Piece | File |
|---|---|
| WIF pool `github-readonly`, provider, SA `gc-inventory`, its roles, dataset `billing_export` | `infra/bootstrap/inventory.tf` |
| Report generator (also runs locally) | `scripts/gcp-inventory.sh` |
| Workflow, job `gcp / inventory` | `.github/workflows/gcp-inventory.yml` |
| Daily cost e-mail (also prints locally) | `scripts/gcp-cost-email.sh` |

## Security model

* **No keys.** The workflow gets a short-lived token through Workload Identity
  Federation. The org policy `iam.disableServiceAccountKeyCreation` stays on.
* **One workflow, one branch.** The provider rejects every token unless *all* of
  these hold: owner id `110060521`, repository `mainocean/GreenCity`, ref
  `refs/heads/develop`, `workflow_ref` exactly
  `mainocean/GreenCity/.github/workflows/gcp-inventory.yml@refs/heads/develop`,
  event `workflow_dispatch` or `schedule`. PRs, forks, other branches and other
  workflows of this repository cannot get a token. Changing the workflow needs a
  reviewed PR into `develop` (ruleset).
* **A separate pool** from the `github` pool of `envs/dev`: it exists before the
  environment, survives `dev-down.sh`, and a mistake in one pool's condition does
  not widen the other.
* **Narrow roles instead of `roles/viewer`.** Basic Viewer is also `projectViewer`
  on every bucket and can read objects, i.e. the database dumps in the backup
  bucket. The SA gets only:

  | Role | Why | Cannot |
  |---|---|---|
  | `cloudasset.viewer` | one search over all resources | read data |
  | `serviceusage.serviceUsageViewer` | enabled APIs | enable/disable |
  | `compute.viewer` | VMs, disks, addresses, routers/NAT, LB rules | SSH, change |
  | `container.clusterViewer` | cluster settings | read any Kubernetes object |
  | `cloudsql.viewer` | instance settings | connect, export |
  | `storage.bucketViewer` | bucket settings | list or read objects |
  | `bigquery.jobUser` (project) + `bigquery.dataViewer` (dataset `billing_export` only) | cost queries | read any other dataset |
  | `billing.viewer` (billing account, optional) | budgets, billing link | change budgets |

  No Secret Manager payloads, no KMS crypto, no IAM changes.
* **The repository is public**, so the job summary and the artifact are public
  too (any signed-in GitHub user can download artifacts). The script prints names,
  sizes, states, versions and costs only: no IP addresses, no IAM members or
  e-mails, no billing account id. Set the variable `GCP_INVENTORY_COSTS=false` to
  keep costs out as well. The artifact is kept 3 days.
* **Revoke** in one step: `gh variable delete GCP_INVENTORY_SA` (the job is
  skipped), or `gcloud iam service-accounts disable gc-inventory@<project>.iam.gserviceaccount.com`
  (every token stops working).

## Turn it on (owner)

All `gcloud` commands use the dedicated `greencity` configuration, signed in with the
course Google account that owns the GCP project (not a personal account), as in
[infra.md](infra.md#bootstrap-once).

1. Apply the bootstrap ([infra.md](infra.md#bootstrap-once): KMS key with gcloud,
   then phase 1 and phase 2). The new resources are part of it. Optional: put the
   billing account id into `terraform.tfvars` as `inventory_billing_account` so the
   report shows budgets:

   ```bash
   gcloud billing projects describe greencity-devsecops --configuration=greencity --format='value(billingAccountName)'
   ```

2. Set the variables (identifiers, not secrets):

   ```bash
   cd infra/bootstrap
   gh variable set GCP_PROJECT_ID -b greencity-devsecops
   gh variable set GCP_INVENTORY_WIF_PROVIDER -b "$(tofu output -raw inventory_wif_provider)"
   gh variable set GCP_INVENTORY_SA -b "$(tofu output -raw inventory_service_account)"
   ```

3. Run it once: `gh workflow run gcp-inventory.yml --ref develop`, then open the
   run's summary. After that it runs daily and e-mails at 09:00 Kyiv time (see below).

Locally, with your own (broader) rights:
`CLOUDSDK_ACTIVE_CONFIG_NAME=greencity scripts/gcp-inventory.sh greencity-devsecops`.

## Cloud Billing export to BigQuery (console, once)

Costs come from the standard usage cost export. There is no API to switch it on,
so this is done by hand. You need Billing Account Administrator on the billing
account (the course account has it) and the bootstrap applied (it creates the
dataset `billing_export` in the `EU` multi-region and enables the BigQuery and
BigQuery Data Transfer APIs).

1. Sign in to the [Google Cloud console](https://console.cloud.google.com/) with
   the course Google account that owns `greencity-devsecops`. Check the account
   switcher at the top right: a personal account will not see this billing account.
2. **Billing** -> pick the billing account linked to the project -> **Billing export**
   -> tab **BigQuery export**.
3. **Standard usage cost** -> **Edit settings**: project `greencity-devsecops`,
   dataset `billing_export` -> **Save**. Leave detailed and pricing export off (not
   needed, more data).
4. Wait. The table `gcp_billing_export_v1_<billing-account-id>` appears within a few
   hours and is updated several times a day; older usage may not be backfilled.
   Until then the cost sections of the report say `unavailable`.

Check it:

```bash
bq --project_id=greencity-devsecops ls billing_export
```

Do not change the dataset's access in the console: Tofu grants the inventory SA
read access, and project owners have it by default. If you later connect a
BigQuery connector in an AI assistant, sign it in with the same course account and
point it at `greencity-devsecops.billing_export` only.

## Reading the report

* GitHub UI: **Actions** -> **gcp-inventory** -> latest run -> summary.
* API: `gh api 'repos/mainocean/GreenCity/actions/workflows/gcp-inventory.yml/runs?per_page=1'`,
  then `gh api repos/mainocean/GreenCity/actions/runs/<id>/artifacts` and download the
  `gcp-inventory` artifact.

## Daily cost e-mail

After the inventory, the same job sends a short plain-text e-mail: yesterday and
month to date (cost and what you actually pay after credits), trial credit used
since the export started and an estimate of what is left, this month by service,
and the last 7 days. Days are counted in Kyiv time.

The e-mail goes out at 09:00 Kyiv time. GitHub starts scheduled runs late under
load (from 45 minutes to 9 hours was seen) or drops them, so the workflow has three
schedules and a `gcp / schedule gate` job in front of the inventory:

| Schedule (UTC) | Kyiv, winter / summer | What the gate does |
|---|---|---|
| `17 5 * * *` | 07:17 / 08:17 | waits until 09:00 Kyiv, then lets the job run |
| `43 7 * * *` | 09:43 / 10:43 | backup |
| `13 11 * * *` | 13:13 / 14:13 | backup |

Before going on, the gate asks the Actions API (`actions: read`, the run's own
token) whether a successful run of this workflow since midnight Kyiv already has a
successful `E-mail cost summary` step. If so, the run ends there, so there is at
most one scheduled e-mail a day. The wait happens before the Google sign-in, so the
one-hour WIF token cannot expire while waiting. A manual run
(`gh workflow run gcp-inventory.yml --ref develop`) skips the gate and always
sends, which is how to get the e-mail at once when GitHub is late.

It goes out through Gmail SMTP (`smtps://smtp.gmail.com:465`) with an
[app password](https://myaccount.google.com/apppasswords) of the sending Gmail
account (it needs 2-Step Verification). Three repository secrets, set by the owner;
`gh secret set` prompts for the value, so it stays out of the shell history:

```bash
gh secret set COST_EMAIL_SMTP_USER -R mainocean/GreenCity
gh secret set COST_EMAIL_SMTP_PASSWORD -R mainocean/GreenCity
gh secret set COST_EMAIL_TO -R mainocean/GreenCity
```

Until all three exist the step prints `skipped` and the job stays green. Before
the billing export has a table, the e-mail still arrives and says why there are no
numbers. Like the WIF token, the secrets reach only this workflow on `develop`
(scheduled or dispatched runs; pull requests from forks never get secrets).

What the public log shows: `sent` or `skipped`, nothing else. The addresses and the
password are passed to `curl` through a `0600` netrc file, not on the command line.

The numbers are an estimate, not an invoice: the export starts on the day it was
enabled, Google adds usage with a delay of up to a day, and the console
(**Billing -> Overview**) has the exact remaining credit. Set `TRIAL_CREDIT` in the
step's `env` if the starting credit is not 300.

Locally, the same text without sending:

```bash
CLOUDSDK_ACTIVE_CONFIG_NAME=greencity scripts/gcp-cost-email.sh greencity-devsecops
```

Stop the e-mails: `gh secret delete COST_EMAIL_SMTP_PASSWORD -R mainocean/GreenCity`.
