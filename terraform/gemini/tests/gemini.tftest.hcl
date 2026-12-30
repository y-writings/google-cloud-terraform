mock_provider "google" {
  override_during = plan

  mock_data "google_project" {
    defaults = { number = "123456789012" }
  }
  mock_resource "google_monitoring_notification_channel" {
    defaults = { name = "projects/mock-project/notificationChannels/123" }
  }
  mock_resource "google_service_account" {
    defaults = {
      email = "gemini-inference@mock-project.iam.gserviceaccount.com"
      name  = "projects/mock-project/serviceAccounts/gemini-inference@mock-project.iam.gserviceaccount.com"
    }
  }
}

variables {
  project_id          = "mock-project"
  billing_account_id  = "AAAAAA-BBBBBB-CCCCCC"
  monthly_budget      = 42
  budget_email        = "alerts@example.invalid"
  inference_principal = "user:caller@example.invalid"
}

run "gemini" {
  command = plan

  assert {
    condition     = output.inference_service_account == "gemini-inference@mock-project.iam.gserviceaccount.com"
    error_message = "Expose the inference service account email from the root."
  }
}

run "services" {
  module {
    source = "../modules/services"
  }

  command = plan

  assert {
    condition = (
      length(google_project_service.required) == 5 &&
      alltrue([for api in google_project_service.required : !api.disable_on_destroy])
    )
    error_message = "Keep shared APIs enabled."
  }
}

run "inference" {
  module {
    source = "../modules/inference"
  }

  command = plan

  assert {
    condition = (
      google_project_iam_member.predict.member == "serviceAccount:${google_service_account.inference.email}" &&
      one(google_project_iam_custom_role.predict.permissions) == "aiplatform.endpoints.predict" &&
      google_service_account_iam_member.caller.service_account_id == google_service_account.inference.name &&
      google_service_account_iam_member.caller.member == var.inference_principal &&
      one(google_project_iam_custom_role.access_token.permissions) == "iam.serviceAccounts.getAccessToken"
    )
    error_message = "Separate project prediction from SA impersonation."
  }
}

run "budget" {
  module {
    source = "../modules/budget"
  }
  variables {
    enabled_services = run.services.enabled
  }

  command = plan

  assert {
    condition = (
      google_billing_budget.project.billing_account == var.billing_account_id &&
      one(google_billing_budget.project.budget_filter[0].projects) == "projects/123456789012" &&
      google_billing_budget.project.budget_filter[0].calendar_period == "MONTH" &&
      google_billing_budget.project.amount[0].specified_amount[0].units == tostring(var.monthly_budget) &&
      toset([for rule in google_billing_budget.project.threshold_rules : rule.threshold_percent if rule.spend_basis == "CURRENT_SPEND"]) == toset([0.5, 0.9, 1]) &&
      google_monitoring_notification_channel.budget.type == "email" &&
      google_monitoring_notification_channel.budget.labels.email_address == var.budget_email &&
      one(google_billing_budget.project.all_updates_rule[0].monitoring_notification_channels) == google_monitoring_notification_channel.budget.name &&
      google_billing_budget.project.all_updates_rule[0].disable_default_iam_recipients
    )
    error_message = "Check monthly project scope, amount, actual spend thresholds and email routing."
  }
}

run "reject_public" {
  command = plan
  variables {
    inference_principal = "allUsers"
  }
  expect_failures = [var.inference_principal]
}

run "reject_authenticated" {
  command = plan
  variables {
    inference_principal = "allAuthenticatedUsers"
  }
  expect_failures = [var.inference_principal]
}

run "reject_group" {
  command = plan
  variables {
    inference_principal = "group:team@example.invalid"
  }
  expect_failures = [var.inference_principal]
}

run "reject_empty" {
  command = plan
  variables {
    inference_principal = ""
  }
  expect_failures = [var.inference_principal]
}

run "reject_wildcard" {
  command = plan
  variables {
    inference_principal = "user:*@example.invalid"
  }
  expect_failures = [var.inference_principal]
}

run "reject_multiple" {
  command = plan
  variables {
    inference_principal = "user:one@example.invalid,user:two@example.invalid"
  }
  expect_failures = [var.inference_principal]
}

run "reject_invalid_inputs" {
  command = plan
  variables {
    project_id         = "123456789012"
    billing_account_id = "invalid"
    budget_email       = "invalid"
    monthly_budget     = 0.5
  }
  expect_failures = [var.project_id, var.billing_account_id, var.budget_email, var.monthly_budget]
}
