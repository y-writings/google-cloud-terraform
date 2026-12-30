resource "google_service_account" "inference" {
  account_id   = "gemini-inference"
  display_name = "Gemini inference"

  depends_on = [google_project_service.required]
}

resource "google_project_iam_custom_role" "predict" {
  project     = var.project_id
  role_id     = "geminiPredict"
  title       = "Gemini prediction"
  permissions = ["aiplatform.endpoints.predict"]

  depends_on = [google_project_service.required]
}

resource "google_project_iam_member" "predict" {
  project = var.project_id
  role    = google_project_iam_custom_role.predict.name
  member  = "serviceAccount:${google_service_account.inference.email}"
}

resource "google_project_iam_custom_role" "access_token" {
  project     = var.project_id
  role_id     = "geminiAccessToken"
  title       = "Gemini inference access token"
  permissions = ["iam.serviceAccounts.getAccessToken"]

  depends_on = [google_project_service.required]
}

resource "google_service_account_iam_member" "caller" {
  service_account_id = google_service_account.inference.name
  role               = google_project_iam_custom_role.access_token.name
  member             = var.inference_principal
}

output "inference_service_account" {
  description = "Service account email for short-lived inference tokens."
  value       = google_service_account.inference.email
}
