variable "project_id" { type = string }

variable "region" {
  type    = string
  default = "europe-central2"
}

variable "zone" {
  type    = string
  default = "europe-central2-a"
}

variable "prefix" {
  type    = string
  default = "gc"
}

variable "env" {
  type    = string
  default = "dev"
}

variable "manage_shared" {
  description = "This env owns project-wide resources (Artifact Registry repo, GitHub WIF pool, plan identity)."
  type        = bool
  default     = true
}

variable "gke_mode" {
  description = "autopilot (default) or standard (zonal, 1 x e2-standard-2, scale to 0 at night)."
  type        = string
  default     = "autopilot"
}

variable "deletion_protection" {
  description = "Protects GKE and Cloud SQL from tofu destroy. Set false only right before tearing dev down."
  type        = bool
  default     = true
}

variable "sql_tier" {
  type    = string
  default = "db-f1-micro"
}

variable "db_password_version" {
  description = "Increase by one to rotate the database password."
  type        = number
  default     = 1
}

variable "hostname" {
  description = "Public hostname for the Gateway. Empty skips the certificate and static IP."
  type        = string
  default     = ""
}

variable "manage_maps_keys" {
  description = "Create the two Google Maps API keys in this project (billing for Maps applies)."
  type        = bool
  default     = false
}

variable "maps_browser_referrers" {
  type    = list(string)
  default = []
}
