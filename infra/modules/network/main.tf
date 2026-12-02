terraform {
  required_version = ">= 1.11.0"

  required_providers {
    google = { source = "hashicorp/google", version = ">= 8.10.0, < 9.0.0" }
  }
}

variable "name" { type = string }
variable "region" { type = string }
variable "subnet_cidr" { type = string }
variable "pods_cidr" { type = string }
variable "services_cidr" { type = string }
variable "psa_address" {
  description = "Start address of the Private Service Access range (Cloud SQL)."
  type        = string
}
variable "psa_prefix_length" {
  type    = number
  default = 16
}

resource "google_compute_network" "this" {
  name                    = var.name
  auto_create_subnetworks = false
  routing_mode            = "REGIONAL"
}

resource "google_compute_subnetwork" "gke" {
  name                     = "${var.name}-gke"
  region                   = var.region
  network                  = google_compute_network.this.id
  ip_cidr_range            = var.subnet_cidr
  private_ip_google_access = true

  secondary_ip_range {
    range_name    = "pods"
    ip_cidr_range = var.pods_cidr
  }

  secondary_ip_range {
    range_name    = "services"
    ip_cidr_range = var.services_cidr
  }

  log_config {
    aggregation_interval = "INTERVAL_5_MIN"
    flow_sampling        = 0.2
    metadata             = "INCLUDE_ALL_METADATA"
  }
}

# --- Egress: Cloud NAT with a reserved IP (Maps backend key is IP-restricted to it)

resource "google_compute_address" "nat" {
  name   = "${var.name}-nat"
  region = var.region
}

resource "google_compute_router" "this" {
  name    = "${var.name}-router"
  region  = var.region
  network = google_compute_network.this.id
}

resource "google_compute_router_nat" "this" {
  name                               = "${var.name}-nat"
  router                             = google_compute_router.this.name
  region                             = var.region
  nat_ip_allocate_option             = "MANUAL_ONLY"
  nat_ips                            = [google_compute_address.nat.self_link]
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"

  log_config {
    enable = true
    filter = "ERRORS_ONLY"
  }
}

# --- Firewall: explicit, logged default deny for ingress --------------------

resource "google_compute_firewall" "deny_all_ingress" {
  name      = "${var.name}-deny-all-ingress"
  network   = google_compute_network.this.id
  direction = "INGRESS"
  priority  = 65000

  deny {
    protocol = "all"
  }
  source_ranges = ["0.0.0.0/0"]

  log_config {
    metadata = "EXCLUDE_ALL_METADATA"
  }
}

resource "google_compute_firewall" "allow_lb_health_checks" {
  name      = "${var.name}-allow-lb-health-checks"
  network   = google_compute_network.this.id
  direction = "INGRESS"
  priority  = 1000

  # 8080 app, 8081 actuator (health checks), 8089 cert-manager ACME HTTP-01
  # solver pods behind the shared Gateway (GC-07).
  allow {
    protocol = "tcp"
    ports    = ["8080", "8081", "8089"]
  }
  source_ranges = ["35.191.0.0/16", "130.211.0.0/22"]
}

# --- Private Service Access for Cloud SQL private IP -------------------------

resource "google_compute_global_address" "psa" {
  name          = "${var.name}-psa"
  purpose       = "VPC_PEERING"
  address_type  = "INTERNAL"
  address       = var.psa_address
  prefix_length = var.psa_prefix_length
  network       = google_compute_network.this.id
}

resource "google_service_networking_connection" "psa" {
  network                 = google_compute_network.this.id
  service                 = "servicenetworking.googleapis.com"
  reserved_peering_ranges = [google_compute_global_address.psa.name]
}

output "network_id" { value = google_compute_network.this.id }
output "network_name" { value = google_compute_network.this.name }
output "subnet_id" { value = google_compute_subnetwork.gke.id }
output "subnet_name" { value = google_compute_subnetwork.gke.name }
output "nat_ip" { value = google_compute_address.nat.address }
output "psa_cidr" { value = "${google_compute_global_address.psa.address}/${google_compute_global_address.psa.prefix_length}" }
output "psa_connection" { value = google_service_networking_connection.psa.id }
