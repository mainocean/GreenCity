locals {
  state_kms_key_id = "projects/${var.project_id}/locations/${var.region}/keyRings/${var.prefix}-tofu/cryptoKeys/tofu-state"

  # Only the APIs this project needs.
  services = [
    "apikeys.googleapis.com",
    "artifactregistry.googleapis.com",
    "bigquery.googleapis.com",
    "bigquerydatatransfer.googleapis.com",
    "billingbudgets.googleapis.com",
    "certificatemanager.googleapis.com",
    "cloudasset.googleapis.com",
    "cloudbilling.googleapis.com",
    "cloudkms.googleapis.com",
    "cloudresourcemanager.googleapis.com",
    "compute.googleapis.com",
    "container.googleapis.com",
    "containersecurity.googleapis.com",
    "geocoding-backend.googleapis.com",
    "iam.googleapis.com",
    "iamcredentials.googleapis.com",
    "logging.googleapis.com",
    "maps-backend.googleapis.com",
    "monitoring.googleapis.com",
    "places-backend.googleapis.com",
    "secretmanager.googleapis.com",
    "servicenetworking.googleapis.com",
    "sqladmin.googleapis.com",
    "storage.googleapis.com",
    "sts.googleapis.com",
  ]
}

data "google_project" "this" {}

resource "google_project_service" "this" {
  for_each = toset(local.services)

  service            = each.value
  disable_on_destroy = false
}

# --- Cloud KMS key for OpenTofu state encryption -----------------------------
# Created by gcloud before the first run (the state is encrypted with it from
# the very first write), then adopted here.

import {
  to = google_kms_key_ring.tofu
  id = "projects/${var.project_id}/locations/${var.region}/keyRings/${var.prefix}-tofu"
}

import {
  to = google_kms_crypto_key.state
  id = local.state_kms_key_id
}

resource "google_kms_key_ring" "tofu" {
  name     = "${var.prefix}-tofu"
  location = var.region

  depends_on = [google_project_service.this]
}

resource "google_kms_crypto_key" "state" {
  name            = "tofu-state"
  key_ring        = google_kms_key_ring.tofu.id
  purpose         = "ENCRYPT_DECRYPT"
  rotation_period = "7776000s" # 90 days; AES-GCM key saturation

  lifecycle {
    prevent_destroy = true
  }
}

resource "google_kms_crypto_key_iam_member" "admin" {
  crypto_key_id = google_kms_crypto_key.state.id
  role          = "roles/cloudkms.cryptoKeyEncrypterDecrypter"
  member        = var.admin_member
}

# --- GCS bucket for remote state ---------------------------------------------

resource "google_storage_bucket" "state" {
  name                        = "${var.project_id}-tofu-state"
  location                    = var.region
  storage_class               = "STANDARD"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = false

  versioning {
    enabled = true
  }

  soft_delete_policy {
    retention_duration_seconds = 604800 # 7 days
  }

  lifecycle_rule {
    condition {
      num_newer_versions = 20
      with_state         = "ARCHIVED"
    }
    action {
      type = "Delete"
    }
  }

  depends_on = [google_project_service.this]
}

# --- Guardrails ----------------------------------------------------------------

# Org policies work only for projects inside an organization. Without one the
# equivalent settings are documented in docs/infra.md ("No organization").
resource "google_org_policy_policy" "bool" {
  for_each = var.org_id == "" ? toset([]) : toset([
    "iam.disableServiceAccountKeyCreation",
    "iam.disableServiceAccountKeyUpload",
    "storage.publicAccessPrevention",
    "sql.restrictPublicIp",
    "compute.requireOsLogin",
  ])

  name   = "projects/${var.project_id}/policies/${each.value}"
  parent = "projects/${var.project_id}"

  spec {
    rules {
      enforce = "TRUE"
    }
  }
}

resource "google_billing_budget" "monthly" {
  count = var.billing_account == "" ? 0 : 1

  billing_account = var.billing_account
  display_name    = "${var.prefix}-monthly-budget"

  budget_filter {
    projects = ["projects/${data.google_project.this.number}"]
    # During the free trial everything is paid by credits; without this the
    # budget would always show $0 and never alert.
    credit_types_treatment = "EXCLUDE_ALL_CREDITS"
  }

  amount {
    specified_amount {
      currency_code = "USD"
      units         = tostring(var.budget_amount_usd)
    }
  }

  dynamic "threshold_rules" {
    for_each = [0.5, 0.9, 1.0]
    content {
      threshold_percent = threshold_rules.value
    }
  }

  all_updates_rule {
    monitoring_notification_channels = [for c in google_monitoring_notification_channel.budget : c.id]
    disable_default_iam_recipients   = false
  }

  depends_on = [google_project_service.this]
}

resource "google_monitoring_notification_channel" "budget" {
  for_each = var.billing_account == "" ? toset([]) : toset(var.budget_emails)

  display_name = "budget-${each.value}"
  type         = "email"
  labels = {
    email_address = each.value
  }

  depends_on = [google_project_service.this]
}
