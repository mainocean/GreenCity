terraform {
  required_version = ">= 1.11.0"

  required_providers {
    google = { source = "hashicorp/google", version = ">= 8.10.0, < 9.0.0" }
  }
}

variable "prefix" { type = string }
variable "nat_ip" { type = string }
variable "browser_referrers" { type = list(string) }
variable "secret_ids" {
  type = object({
    backend = string
    browser = string
  })
}

# Backend key: Geocoding + Places, only from the Cloud NAT IP.
resource "google_apikeys_key" "backend" {
  name         = "${var.prefix}-maps-backend"
  display_name = "GreenCity backend (Geocoding, Places)"

  restrictions {
    api_targets {
      service = "geocoding-backend.googleapis.com"
    }
    api_targets {
      service = "places-backend.googleapis.com"
    }
    server_key_restrictions {
      allowed_ips = [var.nat_ip]
    }
  }
}

# Browser key: Maps JavaScript + Places, only from our admin pages.
resource "google_apikeys_key" "browser" {
  name         = "${var.prefix}-maps-browser"
  display_name = "GreenCity admin pages (Maps JavaScript)"

  restrictions {
    api_targets {
      service = "maps-backend.googleapis.com"
    }
    api_targets {
      service = "places-backend.googleapis.com"
    }
    browser_key_restrictions {
      allowed_referrers = var.browser_referrers
    }
  }
}

# key_string is in the (KMS-encrypted) state; it goes straight to Secret Manager.
resource "google_secret_manager_secret_version" "backend" {
  secret      = var.secret_ids.backend
  secret_data = google_apikeys_key.backend.key_string
}

resource "google_secret_manager_secret_version" "browser" {
  secret      = var.secret_ids.browser
  secret_data = google_apikeys_key.browser.key_string
}
