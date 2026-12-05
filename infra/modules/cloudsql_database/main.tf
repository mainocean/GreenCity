# One more database with its own user on an existing Cloud SQL instance, and
# its datasource-url/username/password in Secret Manager (GC-21: GreenCityUser
# keeps its own schema and must not share GreenCity's database or user).
terraform {
  required_version = ">= 1.11.0"

  required_providers {
    google = { source = "hashicorp/google", version = ">= 8.10.0, < 9.0.0" }
    random = { source = "hashicorp/random", version = ">= 3.7.0, < 4.0.0" }
  }
}

variable "instance_name" { type = string }
variable "private_ip" { type = string }
variable "database" { type = string }
variable "db_user" { type = string }
variable "password_version" {
  description = "Bump to rotate the DB password (write-only attributes are not diffed)."
  type        = number
  default     = 1
}
variable "secret_ids" {
  description = "Secret Manager ids for the datasource url, username and password."
  type = object({
    url      = string
    username = string
    password = string
  })
}

resource "google_sql_database" "this" {
  name     = var.database
  instance = var.instance_name
}

# Same as modules/cloudsql: the password exists only as an ephemeral value and
# in write-only attributes, never in the state file or the plan.
ephemeral "random_password" "db" {
  length           = 32
  special          = true
  override_special = "-_=+"
}

resource "google_sql_user" "this" {
  name                = var.db_user
  instance            = var.instance_name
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
  secret_data = google_sql_user.this.name
}

resource "google_secret_manager_secret_version" "url" {
  secret      = var.secret_ids.url
  secret_data = "jdbc:postgresql://${var.private_ip}:5432/${google_sql_database.this.name}?sslmode=require"
}

output "database" { value = google_sql_database.this.name }
