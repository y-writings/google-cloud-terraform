# google-cloud-terraform

Google Cloud 用の Terraform ルートです。現時点で管理するリソースはありません。

## 静的チェック

Node.js と mise を用意し、設定内容を確認してから実行します。

```sh
mise trust
mise install
mise run check
```

PR とローカルで共通の `scripts/check-terraform.sh` は一時ディレクトリを使って
`terraform init -backend=false -lockfile=readonly` を実行し、fmt、validate、
TFLint、Trivy で検査します。Google Cloud の認証は不要です。
ローカルでは共通のリンターも実行します。

## ローカルから GCS を使う場合

事前に用意した専用の GCS バケットに prefix `google-cloud-terraform` で
state を保存します。バケットのバージョニングを有効にし、アクセスを制限します。
既存のサービスアカウントには対象バケットでのオブジェクト管理権限と、
管理対象に必要な最小権限を付与しておきます。利用者にはそのアカウントの
Service Account Token Creator 権限が必要です。

mise を有効化したシェルで、1Password などからバケット名を
`TF_STATE_BUCKET`、プロジェクト ID を `TF_VAR_project_id`、借用先メールを
`TF_SERVICE_ACCOUNT` に実行時だけ渡します。個人設定や値はコミットしません。
サービスアカウント鍵は作成せず、Google Cloud CLI で権限借用する
[Application Default Credentials (ADC)](https://cloud.google.com/docs/authentication/set-up-adc-local-dev-environment)
を設定します。ADC はローカルに保存され、他のアプリにも使われます。

```sh
gcloud auth application-default login --impersonate-service-account="${TF_SERVICE_ACCOUNT:?}"
terraform init -lockfile=readonly -backend-config="bucket=${TF_STATE_BUCKET:?}"
terraform plan -out=tfplan
```

対象のプロジェクト、バケットと差分を確認し、承認した場合だけ次を実行します。
保存した plan には機密情報が含まれ得るため、共有せず使用後に削除します。

```sh
terraform apply tfplan
```

## バージョンと配布物の確認

2026-12-30 に [Terraform Releases](https://releases.hashicorp.com/terraform/) と
[公式 Registry](https://registry.terraform.io/v1/providers/hashicorp/google)
の安定版を確認し、[Terraform 1.17.3](https://releases.hashicorp.com/terraform/1.17.3/)
と [Google 8.12.0](https://releases.hashicorp.com/terraform-provider-google/8.12.0/)
に固定しました。両方の SHA256SUMS の署名を GPG で検証し、
[公式の主鍵指紋](https://developer.hashicorp.com/well-architected-framework/verify-hashicorp-binary)
`C874 011F 0AB4 0511 0D02 1055 3436 5D94 72D7 468F` と照合しました。
darwin_arm64 と linux_amd64 の ZIP も署名済みの SHA-256 と一致しました。

[HCSEC-2026-64](https://discuss.hashicorp.com/t/78844)
では Terraform と GCP を含む公式 provider の整合性確認が完了し、
公式配布経路にも改変の証拠はありません。両版の署名日はそれぞれ
12 月 2 日と 11 月 17 日で、12 月 5 日の検知以前です。
この事象による影響を示す証拠は確認されていません。

CI は [TFLint 0.66.0](https://github.com/terraform-linters/tflint/releases/tag/v0.66.0)
と [Trivy 0.77.0](https://github.com/aquasecurity/trivy/releases/tag/v0.77.0)
の公式リリースの SHA-256 も照合します。
[3 月の侵害](https://github.com/aquasecurity/trivy/security/advisories/GHSA-69fq-xp46-6x23)
対象の Trivy 0.69.4、Docker Hub 版 0.69.5・0.69.6、
trivy-action、setup-trivy は使いません。

更新時は配布元と署名を再確認し、mise と CI の固定値も更新します。
次のコマンドで再生成した `.terraform.lock.hcl` の差分をレビューしてコミットします。

```sh
terraform providers lock -platform=darwin_arm64 -platform=linux_amd64
```
