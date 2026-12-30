#!/usr/bin/env bash
set -euo pipefail

# Keep the backend-disabled initialization separate from local GCS metadata.
TF_DATA_DIR=$(mktemp -d)
export TF_DATA_DIR
trap 'rm -rf "$TF_DATA_DIR"' EXIT
terraform init -backend=false -lockfile=readonly -input=false
terraform fmt -check -recursive
terraform validate
tflint --recursive
trivy config --misconfig-scanners terraform --skip-check-update --exit-code 1 --skip-dirs .terraform .
