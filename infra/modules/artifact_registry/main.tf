terraform {
  required_version = ">= 1.11.0"

  required_providers {
    google = { source = "hashicorp/google", version = ">= 8.10.0, < 9.0.0" }
  }
}

variable "region" { type = string }
variable "repository_id" { type = string }
variable "keep_recent" {
  type    = number
  default = 20
}
variable "vulnerability_scanning" {
  description = "Artifact Analysis scanning is billed per image; off by default (Trivy scans in CI)."
  type        = bool
  default     = false
}

resource "google_artifact_registry_repository" "this" {
  repository_id = var.repository_id
  location      = var.region
  format        = "DOCKER"
  description   = "GreenCity application images (signed with cosign)"

  docker_config {
    immutable_tags = true
  }

  vulnerability_scanning_config {
    enablement_config = var.vulnerability_scanning ? "INHERITED" : "DISABLED"
  }

  cleanup_policy_dry_run = false

  cleanup_policies {
    id     = "delete-untagged-14d"
    action = "DELETE"
    condition {
      tag_state  = "UNTAGGED"
      older_than = "1209600s"
    }
  }

  cleanup_policies {
    id     = "keep-recent"
    action = "KEEP"
    most_recent_versions {
      keep_count = var.keep_recent
    }
  }
}

output "id" { value = google_artifact_registry_repository.this.id }
output "name" { value = google_artifact_registry_repository.this.name }
output "url" { value = "${var.region}-docker.pkg.dev/${google_artifact_registry_repository.this.project}/${google_artifact_registry_repository.this.repository_id}" }
