"""First-use preparation; the caller is the administrator, not Terraform's SA."""

import json
import os
import re
import subprocess
import sys


PROJECT_ROLES = (
    "roles/serviceusage.serviceUsageAdmin",
    "roles/resourcemanager.projectIamAdmin",
    "roles/iam.roleAdmin",
    "roles/iam.serviceAccountAdmin",
    "roles/monitoring.notificationChannelEditor",
)
PREREQUISITE_APIS = (
    "serviceusage.googleapis.com",
    "cloudresourcemanager.googleapis.com",
    "storage.googleapis.com",
    "iam.googleapis.com",
    "iamcredentials.googleapis.com",
)


def read(*args):
    return subprocess.run(
        ["gcloud", *args], check=True, text=True, stdout=subprocess.PIPE
    ).stdout.strip()


def prepare():
    project = os.environ["TF_VAR_project_id"]
    billing = os.environ["TF_VAR_billing_account_id"]
    bucket = os.environ["TF_STATE_BUCKET"]
    account = os.environ["TF_SERVICE_ACCOUNT"]
    name, domain = account.split("@", 1)
    if (domain != f"{project}.iam.gserviceaccount.com"
            or not re.fullmatch(r"[a-z][a-z0-9-]{4,28}[a-z0-9]", name)
            or name == "gemini-inference"):
        sys.exit("Use a separate management service account in the configured project.")

    if os.environ.get("CLOUDSDK_AUTH_ACCESS_TOKEN"):
        sys.exit("Remove gcloud authentication overrides for the bootstrap session.")
    operator = read("auth", "list", "--filter=status:ACTIVE", "--format=value(account)")
    if not re.fullmatch(r"[^\s@]+@[^\s@]+", operator) or operator.endswith(".gserviceaccount.com"):
        sys.exit("Run gcloud auth login as the human administrator first.")
    # Explicit --account alone does not override an impersonation configured in gcloud.
    for prop in ("auth/impersonate_service_account", "auth/credential_file_override",
                 "auth/access_token_file"):
        if read("config", "get-value", prop) not in ("", "(unset)"):
            sys.exit("Remove gcloud authentication overrides for the bootstrap session.")

    scope = (f"--project={project}", f"--account={operator}", "--quiet")

    def info(*args):
        return read(*scope, *args)

    def change(*args):
        subprocess.run(["gcloud", *scope, *args], check=True, stdout=subprocess.DEVNULL)

    print(f"Project: {project}\nBilling account: {billing}\nState bucket: {bucket}")
    print(f"Management SA: {account}\nAdministrator: {operator}")
    print("Prepare prerequisite APIs, state bucket, and scoped management permissions.")
    print("The project IAM role can change project permissions; the billing role can manage")
    print("budgets and view costs for the entire billing account, not just this project.")
    if input("Continue with these resources? [yes/no] ") != "yes":
        sys.exit("Bootstrap cancelled.")

    linked = json.loads(info("billing", "projects", "describe", project, "--format=json"))
    if linked.get("billingEnabled") is not True or linked.get("billingAccountName") != f"billingAccounts/{billing}":
        sys.exit("The project must already be linked to the configured, active billing account.")

    print("Preparing prerequisite APIs...")
    change("services", "enable", *PREREQUISITE_APIS)

    url = f"gs://{bucket}"
    # Listing in the target project distinguishes absence from an inaccessible foreign bucket.
    existing = info("storage", "buckets", "list", "--format=value(name)").splitlines()
    if bucket not in existing:
        change("storage", "buckets", "create", url, "--location=asia-northeast1",
               "--uniform-bucket-level-access", "--public-access-prevention")
    metadata = json.loads(info("storage", "buckets", "describe", url, "--raw", "--format=json"))
    iam = metadata.get("iamConfiguration", {})
    if (iam.get("uniformBucketLevelAccess", {}).get("enabled") is not True
            or iam.get("publicAccessPrevention") != "enforced"):
        sys.exit("Existing state bucket must have uniform access and public access prevention. "
                 "No bucket IAM or ACL was changed; inspect its use before hardening.")
    if metadata.get("versioning", {}).get("enabled") is not True:
        change("storage", "buckets", "update", url, "--versioning")
        metadata = json.loads(info("storage", "buckets", "describe", url, "--raw", "--format=json"))
        if metadata.get("versioning", {}).get("enabled") is not True:
            sys.exit("State bucket versioning was not confirmed.")

    print("Preparing management service account...")
    accounts = json.loads(info("iam", "service-accounts", "list", "--format=json"))
    matching = next((sa for sa in accounts if sa.get("email") == account), None)
    if matching is None:
        change("iam", "service-accounts", "create", name, "--display-name=Terraform management")
    elif matching.get("disabled"):
        sys.exit("The configured management service account is disabled.")

    member = f"--member=serviceAccount:{account}"
    for role in PROJECT_ROLES:
        change("projects", "add-iam-policy-binding", project, member,
               f"--role={role}", "--condition=None")
    change("storage", "buckets", "add-iam-policy-binding", url, member,
           "--role=roles/storage.objectAdmin", "--condition=None")
    change("billing", "accounts", "add-iam-policy-binding", billing, member,
           "--role=roles/billing.costsManager")
    change("iam", "service-accounts", "add-iam-policy-binding", account,
           f"--member=user:{operator}", "--role=roles/iam.serviceAccountTokenCreator",
           "--condition=None")
    print("Bootstrap complete. Next: mise run gemini:adc, tfinit, and gemini:plan.")


try:
    prepare()
except (OSError, ValueError, KeyError, EOFError, subprocess.CalledProcessError):
    sys.exit("Bootstrap stopped. Check the operation above; rerun after resolving the cause.")
