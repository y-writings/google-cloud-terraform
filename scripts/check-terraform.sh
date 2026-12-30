#!/usr/bin/env bash
set -euo pipefail

# Keep backend metadata and test data separate from any local GCS setup.
TF_DATA_DIR=$(mktemp -d)
export TF_DATA_DIR
trap 'rm -rf "$TF_DATA_DIR"' EXIT
root=terraform/gemini
terraform -chdir="$root" init -backend=false -lockfile=readonly -input=false
terraform fmt -check -recursive terraform
terraform -chdir="$root" validate
terraform -chdir="$root" test -filter=tests/gemini.tftest.hcl
tflint --recursive --config="$PWD/.tflint.hcl" --chdir=terraform
# Also scan modules independently of the root that imports them.
for target in terraform terraform/modules; do
  trivy config --misconfig-scanners terraform --skip-check-update --exit-code 1 --skip-dirs .terraform "$target"
done
