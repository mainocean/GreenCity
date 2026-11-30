# Phase 2 backend. During phase 1 the git-ignored local_override.tf switches
# this to a local backend (see docs/infra.md "Bootstrap").
terraform {
  backend "gcs" {
    bucket = "${var.project_id}-tofu-state"
    prefix = "bootstrap"
  }
}
