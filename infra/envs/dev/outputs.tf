output "project_id" { value = var.project_id }
output "project_number" { value = data.google_project.this.number }
output "region" { value = var.region }
output "github_wif_provider" { value = module.iam.github_wif_provider }
output "tofu_plan_service_account" { value = module.iam.plan_service_account }
output "artifact_registry_url" { value = module.artifact_registry.url }
output "gke_cluster" { value = module.gke.name }
output "gke_location" { value = module.gke.location }
output "gke_dns_endpoint" { value = module.gke.dns_endpoint }
output "nat_ip" { value = module.network.nat_ip }
output "cloudsql_private_ip" { value = module.cloudsql.private_ip }
output "psa_cidr" { value = module.network.psa_cidr }
output "app_service_account" { value = module.iam.app_service_account }
output "backup_bucket" { value = module.backups.name }
output "user_service_account" { value = module.iam.user_service_account }
output "llm_gateway_service_account" { value = module.iam.llm_gateway_service_account }
output "user_files_bucket" { value = module.user_files.name }
output "user_database" { value = module.user_db.database }
output "secret_prefix" { value = local.secret_prefix }
output "certificate_map" { value = try(module.certificate[0].certificate_map, "") }
output "gateway_address_name" { value = google_compute_global_address.gateway.name }
output "gateway_ip" { value = google_compute_global_address.gateway.address }
output "dev_hostnames" {
  description = "Hostnames for the chart and Argo CD values (cert-manager + Let's Encrypt)."
  value = {
    greencity      = "greencity.${replace(google_compute_global_address.gateway.address, ".", "-")}.sslip.io"
    argocd         = "argocd.${replace(google_compute_global_address.gateway.address, ".", "-")}.sslip.io"
    greencity_user = "greencity-user.${replace(google_compute_global_address.gateway.address, ".", "-")}.sslip.io"
  }
}
