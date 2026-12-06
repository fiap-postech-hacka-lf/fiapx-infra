# Aplicada localmente: bucket fiapx-tfstate-<accountId>,
# key fiapx-infra/poc-presign/terraform.tfstate, region us-east-1, use_lockfile=true.
terraform {
  backend "s3" {}
}
