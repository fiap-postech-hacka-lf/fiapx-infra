# Só os tópicos (ADR-H-14): as filas e as assinaturas pertencem aos consumidores.
# Sem criptografia SSE: o catálogo de eventos não a usa e a assinatura de uma fila SQS
# em tópico com chave gerenciada exige permissões de KMS que o Academy não dá.
resource "aws_sns_topic" "video_eventos" {
  name = "fiapx-video-eventos"
}

resource "aws_sns_topic" "processamento_eventos" {
  name = "fiapx-processamento-eventos"
}
