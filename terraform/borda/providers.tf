provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Projeto     = "fiapx"
      Stack       = "borda"
      Ciclo       = "persistente"
      ManagedBy   = "terraform"
      Repositorio = "fiapx-infra"
    }
  }
}
