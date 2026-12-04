terraform {
  required_version = ">= 1.11.0"

  required_providers {
    google = { source = "hashicorp/google", version = ">= 8.10.0, < 9.0.0" }
  }
}

variable "name" { type = string }
variable "project_id" { type = string }
variable "region" { type = string }
variable "zone" {
  description = "Zone for the Standard (zonal) mode."
  type        = string
}
variable "mode" {
  description = "autopilot (regional, billed per pod request) or standard (zonal, one small node pool)."
  type        = string
  default     = "autopilot"
  validation {
    condition     = contains(["autopilot", "standard"], var.mode)
    error_message = "mode must be autopilot or standard."
  }
}
variable "network_id" { type = string }
variable "subnet_id" { type = string }
variable "release_channel" {
  type    = string
  default = "REGULAR"
}
variable "deletion_protection" {
  type    = bool
  default = true
}
variable "node_machine_type" {
  type    = string
  default = "e2-standard-2"
}
variable "node_count" {
  type    = number
  default = 1
}
variable "spot_nodes" {
  type    = bool
  default = false
}

locals {
  autopilot = var.mode == "autopilot"
  node_roles = [
    "roles/logging.logWriter",
    "roles/monitoring.metricWriter",
    "roles/monitoring.viewer",
    "roles/stackdriver.resourceMetadata.writer",
    "roles/artifactregistry.reader",
  ]
}

# Dedicated, minimal node identity instead of the Compute Engine default SA.
resource "google_service_account" "nodes" {
  account_id   = "${var.name}-nodes"
  display_name = "GKE nodes (${var.name})"
}

resource "google_project_iam_member" "nodes" {
  for_each = toset(local.node_roles)

  project = var.project_id
  role    = each.value
  member  = google_service_account.nodes.member
}

resource "google_container_cluster" "this" {
  name                = var.name
  location            = local.autopilot ? var.region : var.zone
  network             = var.network_id
  subnetwork          = var.subnet_id
  deletion_protection = var.deletion_protection

  resource_labels = {
    app = "greencity"
  }

  enable_autopilot = local.autopilot ? true : null

  # Standard: drop the default pool, a managed pool is defined below.
  remove_default_node_pool = local.autopilot ? null : true
  initial_node_count       = local.autopilot ? null : 1
  datapath_provider        = local.autopilot ? null : "ADVANCED_DATAPATH" # Dataplane V2 (Autopilot always has it)

  ip_allocation_policy {
    cluster_secondary_range_name  = "pods"
    services_secondary_range_name = "services"
  }

  private_cluster_config {
    enable_private_nodes = true
  }

  # Control plane reachable only through the DNS-based endpoint, authorised by
  # IAM (no public IP endpoint, no authorised-networks list to maintain).
  control_plane_endpoints_config {
    dns_endpoint_config {
      allow_external_traffic = true
    }
    ip_endpoints_config {
      enabled = false
    }
  }

  release_channel {
    channel = var.release_channel
  }

  dynamic "workload_identity_config" {
    for_each = local.autopilot ? [] : [1]
    content {
      workload_pool = "${var.project_id}.svc.id.goog"
    }
  }

  dynamic "cluster_autoscaling" {
    for_each = local.autopilot ? [1] : []
    content {
      auto_provisioning_defaults {
        service_account = google_service_account.nodes.email
        oauth_scopes    = ["https://www.googleapis.com/auth/cloud-platform"]
      }
    }
  }

  gateway_api_config {
    channel = "CHANNEL_STANDARD"
  }

  security_posture_config {
    mode               = "BASIC"
    vulnerability_mode = "VULNERABILITY_BASIC"
  }

  dynamic "node_config" {
    for_each = local.autopilot ? [] : [1]
    content {
      service_account = google_service_account.nodes.email
      shielded_instance_config {
        enable_secure_boot = true
      }
    }
  }

  # GKE requires at least 48h of maintenance availability in any 32-day
  # window: 8h on each weekend day gives about 64h (4h gave only about 32h).
  maintenance_policy {
    recurring_window {
      start_time = "2026-01-03T00:00:00Z"
      end_time   = "2026-01-03T08:00:00Z"
      recurrence = "FREQ=WEEKLY;BYDAY=SA,SU"
    }
  }

  logging_config {
    enable_components = ["SYSTEM_COMPONENTS", "WORKLOADS"]
  }

  lifecycle {
    ignore_changes = [node_config]
  }
}

resource "google_container_node_pool" "default" {
  count = local.autopilot ? 0 : 1

  name       = "default"
  cluster    = google_container_cluster.this.id
  location   = var.zone
  node_count = var.node_count

  management {
    auto_repair  = true
    auto_upgrade = true
  }

  node_config {
    machine_type    = var.node_machine_type
    spot            = var.spot_nodes
    disk_size_gb    = 30
    disk_type       = "pd-balanced"
    service_account = google_service_account.nodes.email
    oauth_scopes    = ["https://www.googleapis.com/auth/cloud-platform"]

    workload_metadata_config {
      mode = "GKE_METADATA"
    }

    shielded_instance_config {
      enable_secure_boot          = true
      enable_integrity_monitoring = true
    }
  }

  # GC-20: scripts/dev-pause.sh scales the pool to 0 and dev-resume.sh back up.
  # node_count is applied when the pool is created; after that the scripts own it,
  # so a paused stand is not "drift" that the next apply would silently wake up.
  lifecycle {
    ignore_changes = [node_count]
  }
}

output "name" { value = google_container_cluster.this.name }
output "location" { value = google_container_cluster.this.location }
output "dns_endpoint" { value = google_container_cluster.this.control_plane_endpoints_config[0].dns_endpoint_config[0].endpoint }

# The <project>.svc.id.goog pool exists only once the cluster does. depends_on
# makes the IAM bindings that use it (ESO, Kyverno, app SA) wait for the cluster.
output "workload_pool" {
  value      = "${var.project_id}.svc.id.goog"
  depends_on = [google_container_cluster.this]
}
