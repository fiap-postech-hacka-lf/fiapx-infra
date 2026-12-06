# Parâmetros publicados pelas stacks cluster (efêmera) e identidade (persistente).
# Sem o /fiapx/cluster/nlb-dns (ambiente desligado) o plan falha, e é o esperado:
# a borda só é aplicada depois do cluster (scripts/subir-ambiente.sh).
data "aws_ssm_parameter" "nlb_dns" {
  name = "/fiapx/cluster/nlb-dns"
}

data "aws_ssm_parameter" "issuer" {
  name = "/fiapx/identidade/issuer"
}

data "aws_ssm_parameter" "client_id_frontend" {
  name = "/fiapx/identidade/client-id-frontend"
}

data "aws_ssm_parameter" "client_id_testes" {
  name = "/fiapx/identidade/client-id-testes"
}
