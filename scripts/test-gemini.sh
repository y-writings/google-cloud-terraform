#!/usr/bin/env bash
set -euo pipefail

# Exercise the actual mise tasks without loading tools, local config or credentials.
mise_bin=$(command -v mise)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp"/{bin,scripts,.mise,terraform/gemini}
cp scripts/{gemini,check-terraform}.sh "$tmp/scripts/"
sed -n '/^\[tasks\./,$p' .mise/config.toml > "$tmp/.mise/config.toml"
sed 's/= ""/= "mock-value"/' .mise/config.local.toml.example > "$tmp/example.toml"
cd "$tmp"
tmp=$(pwd -P)
cat >bin/terraform <<'STUB'
#!/usr/bin/env bash
printf '<%s>' "$@" >>calls
printf '\n' >>calls
if [[ ${FAIL_INIT:-} && $2 == init ]]; then exit 42; fi
STUB
chmod +x bin/terraform
ln -s terraform bin/tflint
ln -s terraform bin/trivy

run() {
  env -i HOME="$tmp" PATH="$tmp/bin:/usr/bin:/bin" MISE_OFFLINE=1 \
    MISE_TRUSTED_CONFIG_PATHS="$tmp" "$@"
}

keys=(TF_STATE_BUCKET TF_VAR_project_id TF_VAR_inference_principal TF_VAR_billing_account_id
      TF_VAR_monthly_budget TF_VAR_budget_email)
vars=()
for name in "${keys[@]}"; do vars+=("$name=mock-value"); done

task() {
  : >calls
  run "${vars[@]}" "$mise_bin" run "$@"
}
init='<-chdir=terraform/gemini><init><-input=false><-lockfile=readonly><-backend-config=bucket=mock-value>'
task tfinit
[[ $(cat calls) == "$init" ]]
task gemini:plan -- -no-color '-out=local plan'
[[ $(cat calls) == "$init"$'\n''<-chdir=terraform/gemini><plan><-no-color><-out=local plan>' ]]
task gemini:apply -- -lock-timeout=1m
[[ $(cat calls) == "$init"$'\n''<-chdir=terraform/gemini><apply><-lock-timeout=1m>' ]]

for name in "${keys[@]}"; do
  for action in gemini:plan gemini:apply; do
    : >calls
    if run "${vars[@]}" "$name=" "$mise_bin" run "$action" >log 2>&1; then exit 1; fi
    [[ ! -s calls ]] && grep -q "$name" log || exit 1
    if grep -q mock-value log; then exit 1; fi
  done
done
if run "$mise_bin" run tfinit >log 2>&1; then exit 1; fi
[[ ! -s calls ]] && grep -q TF_STATE_BUCKET log || exit 1
for arg in -auto-approve tfplan; do
  if task gemini:apply -- "$arg" >log 2>&1; then exit 1; fi
  [[ ! -s calls ]]
done
if run "${vars[@]}" TF_CLI_ARGS_apply=-auto-approve "$mise_bin" run gemini:apply >log 2>&1; then exit 1; fi
[[ ! -s calls ]]
if run "${vars[@]}" FAIL_INIT=1 "$mise_bin" run gemini:apply >log 2>&1; then exit 1; fi
[[ $(cat calls) == "$init" ]]
: >calls
run "$mise_bin" run tfcheck
grep -q '<init><-backend=false>' calls
if grep -q 'backend-config' calls; then exit 1; fi
mv example.toml .mise/config.local.toml
: >calls
run "$mise_bin" run gemini:plan
[[ $(cat calls) == "$init"$'\n''<-chdir=terraform/gemini><plan>' ]]
echo 'Gemini mise task stub tests passed.'
