data "google_project" "target" {
  project_id = var.project_id
}

resource "google_monitoring_notification_channel" "budget" {
  display_name = "Monthly project budget"
  type         = "email"
  labels = {
    email_address = var.budget_email
  }

  depends_on = [google_project_service.required]
}

resource "google_billing_budget" "project" {
  billing_account = var.billing_account_id
  display_name    = "Monthly budget for ${var.project_id}"

  budget_filter {
    projects        = ["projects/${data.google_project.target.number}"]
    calendar_period = "MONTH"
  }

  amount {
    specified_amount {
      units = tostring(var.monthly_budget)
    }
  }

  dynamic "threshold_rules" {
    for_each = [0.5, 0.9, 1]
    content {
      threshold_percent = threshold_rules.value
      spend_basis       = "CURRENT_SPEND"
    }
  }

  all_updates_rule {
    monitoring_notification_channels = [google_monitoring_notification_channel.budget.name]
    disable_default_iam_recipients   = true
  }

  depends_on = [google_project_service.required]
}
