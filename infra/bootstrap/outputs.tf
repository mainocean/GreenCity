output "project_number" {
  value = data.google_project.this.number
}

output "state_bucket" {
  value = google_storage_bucket.state.name
}

output "state_kms_key_id" {
  value = google_kms_crypto_key.state.id
}

# GC-19: identifiers, not secrets. Set as GitHub variables (docs/gcp-inventory.md).
output "inventory_wif_provider" {
  value = google_iam_workload_identity_pool_provider.inventory.name
}

output "inventory_service_account" {
  value = google_service_account.inventory.email
}
