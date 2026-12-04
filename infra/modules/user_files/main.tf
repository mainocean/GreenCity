terraform {
  required_version = ">= 1.11.0"

  required_providers {
    google = { source = "hashicorp/google", version = ">= 8.10.0, < 9.0.0" }
  }
}

variable "name" { type = string }
variable "region" { type = string }
variable "public_tag_value" {
  description = "Tag value id (tagValues/...) of public-assets=true, the exception from storage.publicAccessPrevention."
  type        = string
}

# User images (avatars, social network images) written by GreenCityUser (GC-21).
# Browsers load them by permanent links stored in the database, so the bucket is
# public-read. Nothing else may go here: no lifecycle deletion, no versioning
# (an overwritten image is never needed back), soft delete keeps 7 days.
resource "google_storage_bucket" "this" {
  name                        = var.name
  location                    = var.region
  storage_class               = "STANDARD"
  uniform_bucket_level_access = true
  public_access_prevention    = "inherited"
  force_destroy               = false
}

# Without this tag the project policy keeps public access prevention enforced
# and the allUsers binding below is rejected.
resource "google_tags_location_tag_binding" "public" {
  parent    = "//storage.googleapis.com/projects/_/buckets/${google_storage_bucket.this.name}"
  tag_value = var.public_tag_value
  location  = var.region
}

# legacyObjectReader = storage.objects.get only: anyone can open a link, nobody
# can list the bucket (roles/storage.objectViewer would allow listing).
resource "google_storage_bucket_iam_member" "public_read" {
  bucket = google_storage_bucket.this.name
  role   = "roles/storage.legacyObjectReader"
  member = "allUsers"

  depends_on = [google_tags_location_tag_binding.public]
}

output "name" { value = google_storage_bucket.this.name }
