#!/usr/bin/env bash
set -euo pipefail

# Keep the caller's installed tools, but isolate all configuration and credentials.
mise_bin=$(command -v mise)
data_dir=${MISE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/mise}
sandbox=$(mktemp -d)
trap 'rm -rf "$sandbox"' EXIT
root=$sandbox/checkout
home=$sandbox/home
mkdir -p "$root"/{.mise,scripts,bin} "$home/.config/yororaji/infra-config-private/google-cloud-terraform"
cp scripts/gemini-config.py scripts/gemini.sh "$root/scripts/"
# Extract the actual tool pin and user-facing ADC task; no other tools are needed.
python_setting=$(sed -n '/^python = /p' .mise/config.toml)
[[ -n $python_setting ]]
{
  printf '[tools]\n%s\n\n' "$python_setting"
  awk '/^\[tasks\."gemini:adc"\]$/ { print; selected=1; next }
       /^\[/ { selected=0 }
       selected { print }' .mise/config.toml
  cat <<'TOML'
[tasks.probe]
run = "python -I -c 'import sys, tomllib; print(sys.version.split()[0])'"
TOML
} >"$root/.mise/config.toml"
cat >"$root/bin/python" <<'STUB'
#!/bin/sh
echo 'Unexpected system Python 3.9' >&2
exit 39
STUB
chmod +x "$root/bin/python"
ln -s python "$root/bin/python3"
cat >"$root/bin/gcloud" <<'STUB'
#!/bin/bash
set -eu
[[ "$*" == "auth application-default login --impersonate-service-account=admin@mock-project.iam.gserviceaccount.com" ]]
touch adc-called
STUB
chmod +x "$root/bin/gcloud"
cat >"$home/.config/yororaji/infra-config-private/google-cloud-terraform/config.toml" <<'TOML'
[env]
TF_SERVICE_ACCOUNT = "admin@mock-project.iam.gserviceaccount.com"
TOML
cd "$root"
run() {
  env -i HOME="$home" PATH="$root/bin:/usr/bin:/bin" MISE_DATA_DIR="$data_dir" \
    MISE_OFFLINE=1 MISE_TASK_RUN_AUTO_INSTALL=false MISE_TRUSTED_CONFIG_PATHS="$root" \
    "$mise_bin" run "$@"
}
expected=${python_setting#*\"}
expected=${expected%\"}
[[ $(run probe) == "$expected" ]]
run gemini:adc
[[ -f adc-called ]]
echo 'Pinned Python and actual ADC task selected instead of the simulated system Python.'
