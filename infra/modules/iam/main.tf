terraform {
  required_version = ">= 1.11.0"

  required_providers {
    google = { source = "hashicorp/google", version = ">= 8.10.0, < 9.0.0" }
  }
}

variable "project_id" { type = string }
variable "project_number" { type = string }
variable "prefix" { type = string }
variable "manage_shared" {
  description = "Create project-wide identities (GitHub pool, plan identity). True in exactly one env."
  type        = bool
  default     = true
}
variable "github_repository" {
  type    = string
  default = "mainocean/GreenCity"
}
variable "github_owner_id" {
  description = "Numeric id of the repository owner (immutable, unlike the name)."
  type        = string
  default     = "110060521"
}
variable "extra_repositories" {
  description = "Other repositories of the same owner whose workflows may use the pool (GC-21: GreenCityUser)."
  type        = list(string)
  default     = ["mainocean/GreenCityUser"]
}
variable "publish_refs" {
  description = "<repository>@<ref> pairs that may push images. A ref alone is not enough: every repository in the pool has its own develop/main."
  type        = list(string)
  default = [
    "mainocean/GreenCity@refs/heads/develop",
    "mainocean/GreenCity@refs/heads/main",
    "mainocean/GreenCityUser@refs/heads/dev",
  ]
}
variable "artifact_registry_repository" {
  description = "Repository resource id (projects/.../repositories/greencity)."
  type        = string
}
variable "state_bucket" { type = string }
variable "state_kms_key_id" { type = string }
variable "workload_pool" {
  description = "<project>.svc.id.goog, available after the cluster exists."
  type        = string
}
variable "eso_namespace" {
  type    = string
  default = "external-secrets"
}
variable "eso_service_account" {
  type    = string
  default = "external-secrets"
}
variable "eso_secret_ids" {
  description = "Secret ids ESO may read."
  type        = map(string)
}
variable "kyverno_principal" {
  description = "Kyverno admission controller KSA (namespace/name). Reads signatures from Artifact Registry for verifyImages (GC-07)."
  type        = string
  default     = "kyverno/kyverno-admission-controller"
}
variable "app_namespace" { type = string }
variable "app_service_account" {
  type    = string
  default = "greencity"
}
variable "backup_bucket" { type = string }
variable "user_service_account" {
  description = "Kubernetes service account of GreenCityUser in app_namespace (GC-21)."
  type        = string
  default     = "greencity-user"
}
variable "user_files_bucket" { type = string }
variable "llm_gateway_principal" {
  description = "Kubernetes service account (namespace/name) of the LiteLLM gateway, the only workload that may call Vertex AI (GC-26)."
  type        = string
  default     = "llm-gateway/litellm"
}

locals {
  pool_name = "projects/${var.project_number}/locations/global/workloadIdentityPools/github"
}

# --- (a) GitHub Actions -> GCP via Workload Identity Federation ----------------

resource "google_iam_workload_identity_pool" "github" {
  count = var.manage_shared ? 1 : 0

  workload_identity_pool_id = "github"
  display_name              = "GitHub Actions"
  description               = "OIDC tokens from GitHub Actions for ${join(", ", concat([var.github_repository], var.extra_repositories))} only"
}

resource "google_iam_workload_identity_pool_provider" "github" {
  count = var.manage_shared ? 1 : 0

  workload_identity_pool_id          = google_iam_workload_identity_pool.github[0].workload_identity_pool_id
  workload_identity_pool_provider_id = "github"
  display_name                       = "GitHub OIDC"

  attribute_mapping = {
    "google.subject"                = "assertion.sub"
    "attribute.repository"          = "assertion.repository"
    "attribute.repository_owner_id" = "assertion.repository_owner_id"
    "attribute.ref"                 = "assertion.ref"
    "attribute.repository_ref"      = "assertion.repository + '@' + assertion.ref"
  }

  # Tokens from any other repository or owner are rejected outright.
  attribute_condition = "assertion.repository_owner_id == '${var.github_owner_id}' && assertion.repository in ${jsonencode(concat([var.github_repository], var.extra_repositories))}"

  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
}

# Only the listed repository@branch pairs may publish images (GreenCity
# develop/main, GreenCityUser dev). PRs and other branches only build.
resource "google_artifact_registry_repository_iam_member" "publish" {
  for_each = var.manage_shared ? toset(var.publish_refs) : toset([])

  repository = var.artifact_registry_repository
  role       = "roles/artifactregistry.writer"
  member     = "principalSet://iam.googleapis.com/${local.pool_name}/attribute.repository_ref/${each.value}"

  depends_on = [google_iam_workload_identity_pool_provider.github]
}

# --- (b) Read-only identity for `tofu plan` in PR CI ----------------------------

resource "google_service_account" "plan" {
  count = var.manage_shared ? 1 : 0

  account_id   = "${var.prefix}-tofu-plan"
  display_name = "OpenTofu plan (read-only, PR CI)"
}

resource "google_service_account_iam_member" "plan_wif" {
  count = var.manage_shared ? 1 : 0

  service_account_id = google_service_account.plan[0].name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${local.pool_name}/attribute.repository/${var.github_repository}"
}

resource "google_project_iam_member" "plan_viewer" {
  count = var.manage_shared ? 1 : 0

  project = var.project_id
  role    = "roles/viewer"
  member  = google_service_account.plan[0].member
}

resource "google_storage_bucket_iam_member" "plan_state" {
  count = var.manage_shared ? 1 : 0

  bucket = var.state_bucket
  role   = "roles/storage.objectViewer"
  member = google_service_account.plan[0].member
}

# Decrypt to read the state; encrypt because the plan file is encrypted too.
resource "google_kms_crypto_key_iam_member" "plan_state" {
  count = var.manage_shared ? 1 : 0

  crypto_key_id = var.state_kms_key_id
  role          = "roles/cloudkms.cryptoKeyEncrypterDecrypter"
  member        = google_service_account.plan[0].member
}

# --- (c) External Secrets Operator: read only the listed secrets ---------------

resource "google_secret_manager_secret_iam_member" "eso" {
  for_each = var.eso_secret_ids

  secret_id = each.value
  role      = "roles/secretmanager.secretAccessor"
  member    = "principal://iam.googleapis.com/projects/${var.project_number}/locations/global/workloadIdentityPools/${var.workload_pool}/subject/ns/${var.eso_namespace}/sa/${var.eso_service_account}"
}

# Kyverno verifies cosign signatures stored next to the images (GC-07).
resource "google_artifact_registry_repository_iam_member" "kyverno" {
  count = var.manage_shared ? 1 : 0

  repository = var.artifact_registry_repository
  role       = "roles/artifactregistry.reader"
  member     = "principal://iam.googleapis.com/projects/${var.project_number}/locations/global/workloadIdentityPools/${var.workload_pool}/subject/ns/${split("/", var.kyverno_principal)[0]}/sa/${split("/", var.kyverno_principal)[1]}"
}

# --- (d) Application identity (GCS backups, V4 signed URLs) --------------------

resource "google_service_account" "app" {
  account_id   = "${var.prefix}-app"
  display_name = "GreenCity application (${var.app_namespace})"
}

resource "google_service_account_iam_member" "app_wi" {
  service_account_id = google_service_account.app.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${var.workload_pool}[${var.app_namespace}/${var.app_service_account}]"
}

# signBlob on itself: V4 signed URLs without a private key file.
resource "google_service_account_iam_member" "app_sign" {
  service_account_id = google_service_account.app.name
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = google_service_account.app.member
}

resource "google_storage_bucket_iam_member" "app_backup" {
  for_each = toset(["roles/storage.objectCreator", "roles/storage.objectViewer"])

  bucket = var.backup_bucket
  role   = each.value
  member = google_service_account.app.member
}

# --- (e) GreenCityUser identity (user files in GCS, GC-21) ---------------------

resource "google_service_account" "user" {
  account_id   = "${var.prefix}-user"
  display_name = "GreenCityUser application (${var.app_namespace})"
}

resource "google_service_account_iam_member" "user_wi" {
  service_account_id = google_service_account.user.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${var.workload_pool}[${var.app_namespace}/${var.user_service_account}]"
}

# objectUser: create, read, overwrite and delete objects; no bucket settings, no IAM.
resource "google_storage_bucket_iam_member" "user_files" {
  bucket = var.user_files_bucket
  role   = "roles/storage.objectUser"
  member = google_service_account.user.member
}

# --- (f) LLM gateway -> Vertex AI (GC-26) ---------------------------------------
# Only the LiteLLM pod holds this identity; the apps get a gateway key, never
# Google credentials. No JSON keys anywhere.

# Narrower than roles/aiplatform.user (which can also create endpoints,
# datasets and jobs): calling models is all the gateway needs.
resource "google_project_iam_custom_role" "llm_predict" {
  role_id     = "${replace(var.prefix, "-", "_")}_llm_predict"
  title       = "LLM gateway: call Vertex AI models"
  description = "generateContent, countTokens and embeddings on Vertex AI models (GC-26)."
  permissions = ["aiplatform.endpoints.predict"]
}

resource "google_service_account" "llm_gateway" {
  account_id   = "${var.prefix}-llm-gateway"
  display_name = "LLM gateway (${var.llm_gateway_principal})"
}

resource "google_service_account_iam_member" "llm_gateway_wi" {
  service_account_id = google_service_account.llm_gateway.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${var.workload_pool}[${var.llm_gateway_principal}]"
}

resource "google_project_iam_member" "llm_gateway_predict" {
  project = var.project_id
  role    = google_project_iam_custom_role.llm_predict.id
  member  = google_service_account.llm_gateway.member
}

# Data Access audit logs: who called which model and when (no prompt text).
resource "google_project_iam_audit_config" "aiplatform" {
  count = var.manage_shared ? 1 : 0

  project = var.project_id
  service = "aiplatform.googleapis.com"

  audit_log_config {
    log_type = "ADMIN_READ"
  }
  audit_log_config {
    log_type = "DATA_READ"
  }
  audit_log_config {
    log_type = "DATA_WRITE"
  }
}

output "github_wif_provider" {
  value = var.manage_shared ? google_iam_workload_identity_pool_provider.github[0].name : ""
}
output "plan_service_account" {
  value = var.manage_shared ? google_service_account.plan[0].email : ""
}
output "app_service_account" { value = google_service_account.app.email }
output "user_service_account" { value = google_service_account.user.email }
output "llm_gateway_service_account" { value = google_service_account.llm_gateway.email }
