provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Projeto     = "fiapx"
      Stack       = "poc-presign"
      Ciclo       = "temporaria"
      ManagedBy   = "terraform"
      Repositorio = "fiapx-infra"
    }
  }
}
