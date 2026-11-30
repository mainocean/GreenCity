output "project_number" {
  value = data.google_project.this.number
}

output "state_bucket" {
  value = google_storage_bucket.state.name
}

output "state_kms_key_id" {
  value = google_kms_crypto_key.state.id
}
