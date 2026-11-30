terraform {
  required_version = ">= 1.11.0" # ephemeral resources and write-only attributes

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "8.10.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "3.9.1"
    }
  }

  backend "gcs" {
    bucket = "${var.project_id}-tofu-state"
    prefix = "envs/dev"
  }

  # Client-side state/plan encryption with the KMS key from infra/bootstrap.
  encryption {
    key_provider "gcp_kms" "state" {
      kms_encryption_key = "projects/${var.project_id}/locations/${var.region}/keyRings/${var.prefix}-tofu/cryptoKeys/tofu-state"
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
    project     = "greencity"
    environment = var.env
    managed-by  = "opentofu"
  }
}
