terraform {
  required_version = ">= 1.11.0"

  required_providers {
    google = { source = "hashicorp/google", version = ">= 8.10.0, < 9.0.0" }
  }
}

variable "prefix" { type = string }
variable "hostname" { type = string }

# Static IP for the Gateway (chart: gateway.staticAddressName). Point the
# hostname's A record at it; the managed certificate then validates through
# load balancer authorization.
resource "google_compute_global_address" "gateway" {
  name = "${var.prefix}-gateway"
}

resource "google_certificate_manager_certificate" "this" {
  name  = "${var.prefix}-cert"
  scope = "DEFAULT"
  managed {
    domains = [var.hostname]
  }
}

resource "google_certificate_manager_certificate_map" "this" {
  name = "${var.prefix}-certmap"
}

resource "google_certificate_manager_certificate_map_entry" "this" {
  name         = "${var.prefix}-certmap-entry"
  map          = google_certificate_manager_certificate_map.this.name
  certificates = [google_certificate_manager_certificate.this.id]
  hostname     = var.hostname
}

output "certificate_map" { value = google_certificate_manager_certificate_map.this.name }
output "gateway_address_name" { value = google_compute_global_address.gateway.name }
output "gateway_ip" { value = google_compute_global_address.gateway.address }
