provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Projeto     = "fiapx"
      Stack       = "mensageria"
      Ciclo       = "efemera"
      ManagedBy   = "terraform"
      Repositorio = "fiapx-infra"
    }
  }
}
