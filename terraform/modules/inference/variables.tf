variable "project_id" {
  description = "Google Cloud project ID supplied at runtime."
  type        = string
  nullable    = false
}

variable "inference_principal" {
  description = "One Google user allowed to impersonate the inference account (user:email)."
  type        = string
  nullable    = false
}
