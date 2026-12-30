module "services" {
  source = "../modules/services"

  project_id = var.project_id
}

module "inference" {
  source = "../modules/inference"

  project_id          = var.project_id
  inference_principal = var.inference_principal

  depends_on = [module.services]
}

module "budget" {
  source = "../modules/budget"

  project_id         = var.project_id
  billing_account_id = var.billing_account_id
  budget_email       = var.budget_email
  monthly_budget     = var.monthly_budget
  enabled_services   = module.services.enabled
}

output "inference_service_account" {
  description = "Service account email for short-lived inference tokens."
  value       = module.inference.inference_service_account
}
