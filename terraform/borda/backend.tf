# Configurado pelo workflow com -backend-config (bucket fiapx-tfstate-<accountId>,
# key fiapx-infra/borda/terraform.tfstate, region us-east-1, use_lockfile=true).
terraform {
  backend "s3" {}
}
