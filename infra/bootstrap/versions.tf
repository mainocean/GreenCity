terraform {
  required_version = ">= 1.11.0"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "8.10.0"
    }
  }

  # State and plan files are encrypted client-side with Cloud KMS. The key ring
  # and key are created with two gcloud commands before the first run and then
  # adopted by the import blocks in main.tf, so no passphrase is ever needed
  # (see docs/infra.md "Bootstrap").
  encryption {
    key_provider "gcp_kms" "state" {
      kms_encryption_key = local.state_kms_key_id
      key_length         = 32
    }
    method "aes_gcm" "kms" {
      keys = key_provider.gcp_kms.state
    }
    state {
      method   = method.aes_gcm.kms
      enforced = true
    }
    plan {
      method   = method.aes_gcm.kms
      enforced = true
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
  default_labels = {
    project    = "greencity"
    managed-by = "opentofu"
  }
}
