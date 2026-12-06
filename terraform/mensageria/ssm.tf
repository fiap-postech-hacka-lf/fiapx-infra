resource "aws_ssm_parameter" "video_eventos_arn" {
  name           = "/fiapx/mensageria/video-eventos-arn"
  type           = "String"
  insecure_value = aws_sns_topic.video_eventos.arn
}

resource "aws_ssm_parameter" "processamento_eventos_arn" {
  name           = "/fiapx/mensageria/processamento-eventos-arn"
  type           = "String"
  insecure_value = aws_sns_topic.processamento_eventos.arn
}
