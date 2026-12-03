# GC-19: read-only inventory of this project from GitHub Actions, no keys.
#
# A dedicated pool (not the `github` pool of envs/dev) so it works before the
# environment exists and survives `dev-down.sh`. The provider accepts exactly one
# workflow file, on `develop`, started by hand or by its schedule; every other
# token from this or any other repository is rejected by the provider itself.
#
# The identity gets narrow viewer roles instead of roles/viewer: basic Viewer is
# also projectViewer on every bucket (legacyObjectReader), i.e. it could read the
# database backups. None of the roles below can read object data, secret payloads,
# database contents or Kubernetes objects.

locals {
  inventory_workflow_ref = "${var.github_repository}/.github/workflows/gcp-inventory.yml@refs/heads/develop"

  inventory_project_roles = [
    "roles/cloudasset.viewer",               # one search over all resources (metadata)
    "roles/serviceusage.serviceUsageViewer", # enabled APIs
    "roles/compute.viewer",                  # VMs, disks, addresses, routers/NAT, LB rules
    "roles/container.clusterViewer",         # GKE clusters (no access to k8s objects)
    "roles/cloudsql.viewer",                 # instance settings, not data
    "roles/storage.bucketViewer",            # bucket settings, no object listing or reads
    "roles/bigquery.jobUser",                # run the cost query below
  ]
}

resource "google_iam_workload_identity_pool" "inventory" {
  workload_identity_pool_id = "github-readonly"
  display_name              = "GitHub read-only"
  description               = "gcp-inventory.yml on develop of ${var.github_repository} only"

  depends_on = [google_project_service.this]
}

resource "google_iam_workload_identity_pool_provider" "inventory" {
  workload_identity_pool_id          = google_iam_workload_identity_pool.inventory.workload_identity_pool_id
  workload_identity_pool_provider_id = "github"
  display_name                       = "GitHub OIDC (inventory)"

  attribute_mapping = {
    "google.subject"       = "assertion.sub"
    "attribute.repository" = "assertion.repository"
    "attribute.ref"        = "assertion.ref"
  }

  attribute_condition = join(" && ", [
    "assertion.repository_owner_id == '${var.github_owner_id}'",
    "assertion.repository == '${var.github_repository}'",
    "assertion.ref == 'refs/heads/develop'",
    "assertion.workflow_ref == '${local.inventory_workflow_ref}'",
    "assertion.event_name in ['workflow_dispatch', 'schedule']",
  ])

  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
}

resource "google_service_account" "inventory" {
  account_id   = "${var.prefix}-inventory"
  display_name = "Read-only project inventory (gcp-inventory.yml)"
  description  = "No keys. Impersonated only via the github-readonly WIF pool."
}

resource "google_service_account_iam_member" "inventory_wif" {
  service_account_id = google_service_account.inventory.name
  role               = "roles/iam.workloadIdentityUser"
  # By attribute, not by the exact `sub`: this repository uses GitHub's immutable
  # subject (repo:<owner>@<id>/<repo>@<id>:...), so a principal:// on the plain
  # "repo:owner/repo:ref:..." string never matches (403 getAccessToken, 03.12).
  # Only tokens that pass the provider's attribute_condition reach this binding.
  member = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.inventory.name}/attribute.ref/refs/heads/develop"
}

resource "google_project_iam_member" "inventory" {
  for_each = toset(local.inventory_project_roles)

  project = var.project_id
  role    = each.value
  member  = google_service_account.inventory.member
}

# Budgets and the project's billing link live on the billing account.
resource "google_billing_account_iam_member" "inventory" {
  count = var.inventory_billing_account == "" ? 0 : 1

  billing_account_id = var.inventory_billing_account
  role               = "roles/billing.viewer"
  member             = google_service_account.inventory.member
}

# --- Cloud Billing export target (docs/gcp-inventory.md) ----------------------
# The export itself is switched on in the console (no API for it). Costs are
# not secret, but the dataset stays private: only the owner and the inventory SA.

resource "google_bigquery_dataset" "billing_export" {
  dataset_id    = "billing_export"
  friendly_name = "Cloud Billing export"
  description   = "Standard usage cost export (GC-19). Filled by Cloud Billing."
  location      = "EU"

  delete_contents_on_destroy = false

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [google_project_service.this]
}

resource "google_bigquery_dataset_iam_member" "inventory" {
  dataset_id = google_bigquery_dataset.billing_export.dataset_id
  role       = "roles/bigquery.dataViewer"
  member     = google_service_account.inventory.member
}
