terraform {
  required_version = ">= 1.11.0"

  required_providers {
    google = { source = "hashicorp/google", version = ">= 8.10.0, < 9.0.0" }
    random = { source = "hashicorp/random", version = ">= 3.7.0, < 4.0.0" }
  }
}

variable "name" { type = string }
variable "region" { type = string }
variable "network_id" { type = string }
variable "psa_connection" {
  description = "Dependency on the Private Service Access connection."
  type        = string
}
variable "tier" {
  type    = string
  default = "db-f1-micro"
}
variable "disk_size_gb" {
  type    = number
  default = 10
}
variable "deletion_protection" {
  type    = bool
  default = true
}
variable "database" {
  type    = string
  default = "greencity"
}
variable "db_user" {
  type    = string
  default = "greencity"
}
variable "password_version" {
  description = "Bump to rotate the DB password (write-only attributes are not diffed)."
  type        = number
  default     = 1
}
variable "secret_ids" {
  description = "Secret Manager ids for datasource-url, datasource-username, datasource-password."
  type = object({
    url      = string
    username = string
    password = string
  })
}

resource "google_sql_database_instance" "this" {
  name                = var.name
  region              = var.region
  database_version    = "POSTGRES_16"
  deletion_protection = var.deletion_protection

  settings {
    edition                     = "ENTERPRISE"
    tier                        = var.tier
    availability_type           = "ZONAL"
    disk_type                   = "PD_SSD"
    disk_size                   = var.disk_size_gb
    disk_autoresize             = true
    deletion_protection_enabled = var.deletion_protection

    ip_configuration {
      ipv4_enabled                                  = false
      private_network                               = var.network_id
      ssl_mode                                      = "ENCRYPTED_ONLY"
      enable_private_path_for_google_cloud_services = false
    }

    backup_configuration {
      enabled                        = true
      start_time                     = "02:00"
      point_in_time_recovery_enabled = true
      transaction_log_retention_days = 7
      backup_retention_settings {
        retained_backups = 7
      }
    }

    maintenance_window {
      day          = 7
      hour         = 3
      update_track = "stable"
    }

    database_flags {
      name  = "cloudsql.iam_authentication"
      value = "on"
    }

    database_flags {
      name  = "log_min_duration_statement"
      value = "-1"
    }

    database_flags {
      name  = "log_connections"
      value = "on"
    }

    database_flags {
      name  = "log_disconnections"
      value = "on"
    }

    database_flags {
      name  = "log_lock_waits"
      value = "on"
    }

    database_flags {
      name  = "log_checkpoints"
      value = "on"
    }

    database_flags {
      name  = "log_temp_files"
      value = "0"
    }

    insights_config {
      query_insights_enabled = true
    }
  }

  # GC-20: scripts/dev-pause.sh stops the instance (activation policy NEVER) and
  # dev-resume.sh starts it (ALWAYS). Tofu leaves that switch to the scripts.
  lifecycle {
    ignore_changes = [settings[0].activation_policy]
  }

  depends_on = [var.psa_connection]
}

resource "google_sql_database" "this" {
  name     = var.database
  instance = google_sql_database_instance.this.name
}

# The password is generated as an ephemeral value and sent only through
# write-only attributes, so it never lands in the state file or the plan.
ephemeral "random_password" "db" {
  length           = 32
  special          = true
  override_special = "-_=+"
}

resource "google_sql_user" "app" {
  name                = var.db_user
  instance            = google_sql_database_instance.this.name
  password_wo         = ephemeral.random_password.db.result
  password_wo_version = var.password_version
}

resource "google_secret_manager_secret_version" "password" {
  secret                 = var.secret_ids.password
  secret_data_wo         = ephemeral.random_password.db.result
  secret_data_wo_version = var.password_version
}

resource "google_secret_manager_secret_version" "username" {
  secret      = var.secret_ids.username
  secret_data = google_sql_user.app.name
}

resource "google_secret_manager_secret_version" "url" {
  secret      = var.secret_ids.url
  secret_data = "jdbc:postgresql://${google_sql_database_instance.this.private_ip_address}:5432/${google_sql_database.this.name}?sslmode=require"
}

output "instance_name" { value = google_sql_database_instance.this.name }
output "connection_name" { value = google_sql_database_instance.this.connection_name }
output "private_ip" { value = google_sql_database_instance.this.private_ip_address }
