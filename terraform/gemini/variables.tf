locals {
  email_pattern = "^[a-zA-Z0-9_+%-]+([.][a-zA-Z0-9_+%-]+)*@([a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?[.])+[a-zA-Z]{2,63}$"
}

variable "inference_principal" {
  description = "One Google user allowed to impersonate the inference account (user:email)."
  type        = string
  nullable    = false

  validation {
    condition = (
      startswith(var.inference_principal, "user:") &&
      can(regex(local.email_pattern, trimprefix(var.inference_principal, "user:"))) &&
      !endswith(lower(var.inference_principal), ".gserviceaccount.com")
    )
    error_message = "Specify a single Google user as user:email."
  }
}

variable "billing_account_id" {
  description = "Linked billing account ID without the billingAccounts/ prefix."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[A-Z0-9]{6}-[A-Z0-9]{6}-[A-Z0-9]{6}$", var.billing_account_id))
    error_message = "Use three groups of six uppercase letters or digits separated by hyphens."
  }
}

variable "monthly_budget" {
  description = "Monthly budget in whole units of the billing account currency."
  type        = number
  nullable    = false

  validation {
    condition     = var.monthly_budget > 0 && floor(var.monthly_budget) == var.monthly_budget && var.monthly_budget <= 9223372036854775807
    error_message = "Specify a positive whole amount within the signed 64-bit range."
  }
}

variable "budget_email" {
  description = "Single email address for Cloud Monitoring budget notifications."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex(local.email_pattern, var.budget_email))
    error_message = "Specify a single email address."
  }
}
