variable "project_id" {
  description = "GCP project id (created by hand with billing attached, see GC-00)."
  type        = string
}

variable "region" {
  description = "Default region for regional resources."
  type        = string
  default     = "europe-central2"
}

variable "prefix" {
  description = "Resource name prefix."
  type        = string
  default     = "gc"
}

variable "admin_member" {
  description = "IAM member that runs tofu locally, e.g. user:me@example.com."
  type        = string
}

variable "org_id" {
  description = "Organization id (greencity-devsecops is in mainoceanm-demo-devops-org: gcloud projects get-ancestors). Empty skips the org policies."
  type        = string
  default     = ""
}

variable "billing_account" {
  description = "Billing account id for the budget. Empty skips it (the course budget greencity-10usd was created by hand on 28.11 and can be imported instead)."
  type        = string
  default     = ""
}

variable "budget_amount_usd" {
  description = "Monthly budget with alerts at 50/90/100%."
  type        = number
  default     = 10
}

variable "budget_emails" {
  description = "Extra email addresses for budget alerts (billing admins always get them)."
  type        = list(string)
  default     = []
}

variable "github_repository" {
  description = "owner/name exactly as GitHub sends it in the OIDC token (case-sensitive)."
  type        = string
  default     = "mainocean/GreenCity"
}

variable "github_owner_id" {
  description = "Numeric id of the repository owner (immutable, unlike the name)."
  type        = string
  default     = "110060521"
}

variable "inventory_billing_account" {
  description = "Billing account id (XXXXXX-XXXXXX-XXXXXX) for roles/billing.viewer of the inventory SA (budgets, billing link). Empty skips it; separate from billing_account so the budget is not created twice."
  type        = string
  default     = ""
}
