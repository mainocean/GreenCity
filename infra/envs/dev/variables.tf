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
  description = "standard (default: zonal, Spot e2-standard-2 nodes) or autopilot."
  type        = string
  default     = "standard"
}

variable "node_count" {
  description = "Nodes in the Standard pool. Two: one e2-standard-2 has ~1930m allocatable CPU, and GKE system pods + Argo CD + add-ons already request ~1700m of it."
  type        = number
  default     = 2
}

variable "spot_nodes" {
  description = "Spot VMs for the Standard pool: ~70% cheaper; Google may reclaim a node at any time (the app restarts on the other one or on its replacement). Changing it recreates the node pool."
  type        = bool
  default     = true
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

variable "user_db_password_version" {
  description = "Increase by one to rotate the GreenCityUser database password (GC-21)."
  type        = number
  default     = 1
}

variable "testers_token_version" {
  description = "Increase by one to rotate the GreenCityUser tester sign-in key (GC-21)."
  type        = number
  default     = 1
}

variable "hostname" {
  description = "Own domain for a Google-managed certificate (optional). Empty: dev uses <ip>.sslip.io with cert-manager."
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
