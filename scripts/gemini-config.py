"""Load only the external inputs for one Gemini task."""

import os
from pathlib import Path
import re
import sys
import tomllib

BUCKET = "TF_STATE_BUCKET"
ACCOUNT = "TF_SERVICE_ACCOUNT"
BUDGET = "TF_VAR_monthly_budget"
EMAIL = r"[a-zA-Z0-9_+%-]+(?:\.[a-zA-Z0-9_+%-]+)*@(?:[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.)+[a-zA-Z]{2,63}"
PATTERNS = {
    BUCKET: r"[a-z0-9][a-z0-9._-]{1,220}[a-z0-9]",
    ACCOUNT: r"[a-zA-Z0-9._-]+@[a-zA-Z0-9.-]+\.gserviceaccount\.com",
    "TF_VAR_project_id": r"[a-z][a-z0-9-]{4,28}[a-z0-9]",
    "TF_VAR_inference_principal": rf"user:(?!.*(?i:\.gserviceaccount\.com)$){EMAIL}",
    "TF_VAR_billing_account_id": r"[A-Z0-9]{6}-[A-Z0-9]{6}-[A-Z0-9]{6}",
    "TF_VAR_budget_email": EMAIL,
}
ALL = (*PATTERNS, BUDGET)
TERRAFORM = tuple(key for key in ALL if key != ACCOUNT)
FIELDS = {
    "init": (BUCKET,),
    "adc": (ACCOUNT,),
    "plan": TERRAFORM,
    "apply": TERRAFORM,
    "compare": ALL,
}


def read_config():
    root = Path(os.environ.pop("YORORAJI_CONFIG_ROOT"))
    if not root.is_absolute():
        raise ValueError
    checkout = Path(__file__).resolve().parents[1]
    root = root.resolve(strict=True)
    path = (root / "google-cloud-terraform/config.toml").resolve(strict=True)
    if (root.is_relative_to(checkout) or path.is_relative_to(checkout)
            or not path.is_relative_to(root) or not path.is_file()):
        raise ValueError
    with path.open("rb") as stream:
        data = tomllib.load(stream)
    env = data["env"]
    if set(data) != {"env"} or not isinstance(env, dict) or env.keys() - set(ALL):
        raise ValueError
    return env


def validated(key, value):
    if key == BUDGET:
        if type(value) is int and 0 < value < 2**63:
            return str(value)
    elif isinstance(value, str) and re.fullmatch(PATTERNS[key], value):
        return value
    raise ValueError


action = sys.argv[1]
try:
    env = read_config()
    selected = {key: validated(key, env[key]) for key in FIELDS[action]}
except (OSError, ValueError, KeyError, RecursionError, RuntimeError):
    sys.exit("Invalid external Gemini configuration.")

if action == "compare":
    if len(sys.argv) != 2 or any(os.getenv(k) != v for k, v in selected.items()):
        sys.exit("Gemini inputs are missing or differ.")
    sys.exit(0)

# Drop unused legacy inputs too. The child runs the original CLI argument guards.
for key in ALL:
    os.environ.pop(key, None)
os.environ.update(selected)
os.execv("scripts/gemini.sh", ["scripts/gemini.sh", *sys.argv[1:]])
