provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Projeto     = "fiapx"
      Stack       = "identidade"
      Ciclo       = "persistente"
      ManagedBy   = "terraform"
      Repositorio = "fiapx-infra"
    }
  }
}
