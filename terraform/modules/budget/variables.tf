variable "project_id" {
  description = "Google Cloud project ID supplied at runtime."
  type        = string
  nullable    = false
}

variable "billing_account_id" {
  description = "Linked billing account ID without the billingAccounts/ prefix."
  type        = string
  nullable    = false
}

variable "monthly_budget" {
  description = "Monthly budget in whole units of the billing account currency."
  type        = number
  nullable    = false
}

variable "budget_email" {
  description = "Single email address for Cloud Monitoring budget notifications."
  type        = string
  nullable    = false
}

variable "enabled_services" {
  description = "API dependency for the channel and budget, independent of project lookup."
  type        = list(string)
}
