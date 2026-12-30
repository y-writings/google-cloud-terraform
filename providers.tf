variable "project_id" {
  description = "Google Cloud project ID supplied at runtime."
  type        = string
  nullable    = false
}

provider "google" {
  project = var.project_id
}
