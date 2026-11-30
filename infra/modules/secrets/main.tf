terraform {
  required_version = ">= 1.11.0"

  required_providers {
    google = { source = "hashicorp/google", version = ">= 8.10.0, < 9.0.0" }
  }
}

variable "prefix" {
  description = "Per-environment prefix, e.g. gc-dev- (matches the chart's externalSecret.remoteKeyPrefix)."
  type        = string
}
variable "region" { type = string }
variable "names" {
  description = "Secret container names (kebab-case). Values are added outside Tofu, except the DB ones."
  type        = list(string)
}

resource "google_secret_manager_secret" "this" {
  for_each = toset(var.names)

  secret_id = "${var.prefix}${each.value}"

  replication {
    user_managed {
      replicas {
        location = var.region
      }
    }
  }

  labels = {
    app = "greencity"
  }
}

output "ids" {
  description = "Map short name -> secret id."
  value       = { for k, s in google_secret_manager_secret.this : k => s.id }
}
