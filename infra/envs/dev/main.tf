locals {
  name          = "${var.prefix}-${var.env}"
  secret_prefix = "${var.prefix}-${var.env}-"
  app_namespace = "greencity-${var.env}"

  secret_names = [
    "datasource-url",
    "datasource-username",
    "datasource-password",
    "jwt-secret-key",
    "mail-username",
    "mail-password",
    "system-email-address",
    "google-api-key",
    "google-map-api-key",
    "open-ai-api-key",
    "client-address",
    "greencity-server-address",
    "greencityuser-server-address",
    "greencity-ubs-server-address",
    # GC-21: GreenCityUser's own database and its tester sign-in key.
    "user-datasource-url",
    "user-datasource-username",
    "user-datasource-password",
    "testers-sign-in-token",
  ]
}

data "google_project" "this" {}

module "network" {
  source = "../../modules/network"

  name          = local.name
  region        = var.region
  subnet_cidr   = "10.10.0.0/20"
  pods_cidr     = "10.16.0.0/16"
  services_cidr = "10.17.0.0/20"
  psa_address   = "10.20.0.0" # chart values-dev.yaml networkPolicy.cloudSqlCidr
}

module "gke" {
  source = "../../modules/gke"

  name                = local.name
  project_id          = var.project_id
  region              = var.region
  zone                = var.zone
  mode                = var.gke_mode
  node_count          = var.node_count
  spot_nodes          = var.spot_nodes
  network_id          = module.network.network_id
  subnet_id           = module.network.subnet_id
  deletion_protection = var.deletion_protection
}

module "artifact_registry" {
  source = "../../modules/artifact_registry"

  region        = var.region
  repository_id = "greencity"
}

module "secrets" {
  source = "../../modules/secrets"

  prefix = local.secret_prefix
  region = var.region
  names  = local.secret_names
}

module "cloudsql" {
  source = "../../modules/cloudsql"

  name                = "${local.name}-pg"
  region              = var.region
  network_id          = module.network.network_id
  psa_connection      = module.network.psa_connection
  tier                = var.sql_tier
  deletion_protection = var.deletion_protection
  password_version    = var.db_password_version
  secret_ids = {
    url      = module.secrets.ids["datasource-url"]
    username = module.secrets.ids["datasource-username"]
    password = module.secrets.ids["datasource-password"]
  }
}

module "user_db" {
  source = "../../modules/cloudsql_database"

  instance_name    = module.cloudsql.instance_name
  private_ip       = module.cloudsql.private_ip
  database         = "greencity_user"
  db_user          = "greencity_user"
  password_version = var.user_db_password_version
  secret_ids = {
    url      = module.secrets.ids["user-datasource-url"]
    username = module.secrets.ids["user-datasource-username"]
    password = module.secrets.ids["user-datasource-password"]
  }
}

# Key for POST /api/testers/sign-in of GreenCityUser (it also checks the
# tester's password). Random, written only through a write-only attribute.
ephemeral "random_password" "testers_sign_in_token" {
  length  = 48
  special = false
}

resource "google_secret_manager_secret_version" "testers_sign_in_token" {
  secret                 = module.secrets.ids["testers-sign-in-token"]
  secret_data_wo         = ephemeral.random_password.testers_sign_in_token.result
  secret_data_wo_version = var.testers_token_version
}

module "backups" {
  source = "../../modules/storage"

  name   = "${local.name}-db-backups"
  region = var.region
}

# Tag public-assets=true from infra/bootstrap: the only way past the project's
# storage.publicAccessPrevention policy.
data "google_tags_tag_key" "public_assets" {
  parent     = "projects/${var.project_id}"
  short_name = "public-assets"
}

data "google_tags_tag_value" "public_assets" {
  parent     = data.google_tags_tag_key.public_assets.id
  short_name = "true"
}

module "user_files" {
  source = "../../modules/user_files"

  name             = "${local.name}-user-files"
  region           = var.region
  public_tag_value = data.google_tags_tag_value.public_assets.id
}

module "iam" {
  source = "../../modules/iam"

  project_id                   = var.project_id
  project_number               = data.google_project.this.number
  prefix                       = var.prefix
  manage_shared                = var.manage_shared
  artifact_registry_repository = module.artifact_registry.id
  state_bucket                 = "${var.project_id}-tofu-state"
  state_kms_key_id             = "projects/${var.project_id}/locations/${var.region}/keyRings/${var.prefix}-tofu/cryptoKeys/tofu-state"
  workload_pool                = module.gke.workload_pool
  eso_secret_ids               = module.secrets.ids
  app_namespace                = local.app_namespace
  backup_bucket                = module.backups.name
  user_files_bucket            = module.user_files.name
}

module "maps_keys" {
  source = "../../modules/apikeys"
  count  = var.manage_maps_keys ? 1 : 0

  prefix            = local.name
  nat_ip            = module.network.nat_ip
  browser_referrers = var.maps_browser_referrers
  secret_ids = {
    backend = module.secrets.ids["google-api-key"]
    browser = module.secrets.ids["google-map-api-key"]
  }
}

# One static IP for the shared Gateway (GreenCity and Argo CD). It exists even
# without an own domain: dev hostnames are derived from it as <ip>.sslip.io.
resource "google_compute_global_address" "gateway" {
  name = "${local.name}-gateway"
}

module "certificate" {
  source = "../../modules/certificate"
  count  = var.hostname == "" ? 0 : 1

  prefix   = local.name
  hostname = var.hostname
}
