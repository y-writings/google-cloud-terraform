"""Run the actual configuration entry point using an isolated HOME and a gcloud stub."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import tomllib

ROOT = Path(__file__).resolve().parents[1]
CONFIG = """[env]
TF_STATE_BUCKET = "mock-state-bucket"
TF_SERVICE_ACCOUNT = "terraform-admin@mock-project.iam.gserviceaccount.com"
TF_VAR_project_id = "mock-project"
TF_VAR_billing_account_id = "AAAAAA-BBBBBB-CCCCCC"
"""
STUB = r'''
import json
import os
from pathlib import Path
import sys

args = sys.argv[1:]
with Path("calls").open("a") as f:
    f.write(json.dumps(args) + "\n")
scenario = os.environ["SCENARIO"]
if args[:2] == ["auth", "list"]:
    print("operator@example.invalid")
    sys.exit(0)
if args[:2] == ["config", "get-value"]:
    print("another-account" if scenario == "override" else "(unset)")
    sys.exit(0)
assert args[:3] == ["--project=mock-project", "--account=operator@example.invalid", "--quiet"]
args = args[3:]
if args[:3] == ["billing", "projects", "describe"]:
    print(json.dumps({"billingEnabled": True,
                      "billingAccountName": "billingAccounts/" + (
                          "XXXXXX-YYYYYY-ZZZZZZ" if scenario == "billing" else "AAAAAA-BBBBBB-CCCCCC")}))
elif args[:3] == ["storage", "buckets", "list"]:
    if scenario == "list-fails":
        sys.exit(42)
    if scenario in ("reuse", "insecure"):
        print("mock-state-bucket")
elif args[:3] == ["storage", "buckets", "describe"]:
    assert "--raw" in args
    print(json.dumps({"iamConfiguration": {
        "uniformBucketLevelAccess": {"enabled": scenario != "insecure"},
        "publicAccessPrevention": "enforced"},
        "versioning": {"enabled": scenario == "reuse" or Path("versioning").exists()}}))
elif args[:3] == ["storage", "buckets", "update"]:
    assert args[-1] == "--versioning"
    if scenario != "versioning-fails":
        Path("versioning").touch()
elif args[:3] == ["iam", "service-accounts", "list"]:
    print(json.dumps([{"email": "terraform-admin@mock-project.iam.gserviceaccount.com"}]
                     if scenario == "reuse" else []))
elif args[:2] in (["services", "enable"], ["projects", "add-iam-policy-binding"]):
    pass
elif args[:3] in (["storage", "buckets", "create"], ["storage", "buckets", "add-iam-policy-binding"],
                   ["iam", "service-accounts", "create"], ["iam", "service-accounts", "add-iam-policy-binding"],
                   ["billing", "accounts", "add-iam-policy-binding"]):
    pass
else:
    raise AssertionError(args)
'''


def case(scenario, config=CONFIG, answer="yes", extra=()):
    with tempfile.TemporaryDirectory() as work:
        base = Path(work)
        project = base / "checkout"
        scripts = project / "scripts"
        scripts.mkdir(parents=True)
        for path in ("gemini-config.py", "gemini-bootstrap.py"):
            shutil.copyfile(ROOT / "scripts" / path, scripts / path)
        home = base / "home"
        home.mkdir()
        external = home / ".config/yororaji/infra-config-private"
        external.parent.mkdir(parents=True)
        clone = home / "workspace/config"
        clone.mkdir(parents=True)
        external.symlink_to(clone, target_is_directory=True)
        if config is not None:
            selected = clone / "google-cloud-terraform/config.toml"
            selected.parent.mkdir()
            selected.write_text(config)
        bin_dir = base / "bin"
        bin_dir.mkdir()
        stub = bin_dir / "gcloud"
        stub.write_text(f"#!{sys.executable}\n" + STUB)
        stub.chmod(0o700)
        env = {"HOME": str(home), "PATH": str(bin_dir), "SCENARIO": scenario,
               "TF_STATE_BUCKET": "stale-bucket",
               "TF_SERVICE_ACCOUNT": "stale@other-project.iam.gserviceaccount.com",
               "TF_VAR_project_id": "stale-project",
               "TF_VAR_billing_account_id": "ZZZZZZ-ZZZZZZ-ZZZZZZ"}
        if scenario == "access-token":
            env["CLOUDSDK_AUTH_ACCESS_TOKEN"] = "synthetic-override"
        result = subprocess.run(
            [sys.executable, "-I", "scripts/gemini-config.py", "bootstrap", *extra],
            cwd=project, env=env, input=answer + "\n", text=True, capture_output=True,
        )
        log = project / "calls"
        calls = [json.loads(line) for line in log.read_text().splitlines()] if log.exists() else []
        assert not any("stale" in " ".join(call) for call in calls)
        return result, calls


def writes(calls):
    return [call[3:] for call in calls if "--quiet" in call and any(
        word in call for word in ("enable", "create", "update", "add-iam-policy-binding"))]


with (ROOT / ".mise/config.toml").open("rb") as stream:
    task = tomllib.load(stream)["tasks"]["gemini:bootstrap"]
assert task["raw"] and task["run"] == "python3 -I scripts/gemini-config.py bootstrap"

result, calls = case("new")
assert result.returncode == 0, result.stderr
changes = writes(calls)
assert changes[0][:2] == ["services", "enable"]
assert ["storage", "buckets", "create", "gs://mock-state-bucket", "--location=asia-northeast1",
        "--uniform-bucket-level-access", "--public-access-prevention"] in changes
assert ["storage", "buckets", "update", "gs://mock-state-bucket", "--versioning"] in changes
assert ["iam", "service-accounts", "create", "terraform-admin", "--display-name=Terraform management"] in changes
assert len([x for x in changes if x[:2] == ["projects", "add-iam-policy-binding"]]) == 5
assert ["storage", "buckets", "add-iam-policy-binding", "gs://mock-state-bucket",
        "--member=serviceAccount:terraform-admin@mock-project.iam.gserviceaccount.com",
        "--role=roles/storage.objectAdmin", "--condition=None"] in changes
assert ["billing", "accounts", "add-iam-policy-binding", "AAAAAA-BBBBBB-CCCCCC",
        "--member=serviceAccount:terraform-admin@mock-project.iam.gserviceaccount.com",
        "--role=roles/billing.costsManager"] in changes
assert ["iam", "service-accounts", "add-iam-policy-binding", "terraform-admin@mock-project.iam.gserviceaccount.com",
        "--member=user:operator@example.invalid", "--role=roles/iam.serviceAccountTokenCreator",
        "--condition=None"] in changes
assert not any("roles/owner" in arg or "roles/editor" in arg or "roles/storage.admin" in arg
               for change in changes for arg in change)
result, calls = case("reuse")
assert result.returncode == 0, result.stderr
assert not any("create" in x or "update" in x for x in writes(calls))
for scenario in ("billing", "override", "access-token"):
    result, calls = case(scenario)
    assert result.returncode != 0 and not writes(calls)
    if scenario == "access-token":
        assert not calls and "synthetic-override" not in result.stderr
for scenario in ("list-fails", "insecure", "versioning-fails"):
    result, calls = case(scenario)
    assert result.returncode != 0 and not any("add-iam-policy-binding" in x for x in writes(calls))
for config in (None, CONFIG.replace("mock-project.iam", "other-project.iam"),
               CONFIG.replace("terraform-admin@", "gemini-inference@")):
    result, calls = case("new", config=config)
    assert result.returncode != 0 and not calls
for answer, extra in (("no", ()), ("yes", ("unexpected",))):
    result, calls = case("new", answer=answer, extra=extra)
    assert result.returncode != 0 and not writes(calls)
print("Bootstrap entry point: first run, existing resources, and failure paths passed.")
