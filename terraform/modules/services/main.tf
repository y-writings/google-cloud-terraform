resource "google_project_service" "required" {
  for_each = toset([
    "aiplatform.googleapis.com",
    "billingbudgets.googleapis.com",
    "iam.googleapis.com",
    "iamcredentials.googleapis.com",
    "monitoring.googleapis.com",
  ])

  project            = var.project_id
  service            = each.key
  disable_on_destroy = false
}

output "enabled" {
  description = "Services enabled before dependent resources can be created."
  value       = keys(google_project_service.required)
}
