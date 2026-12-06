mock_provider "aws" {
  mock_resource "aws_sns_topic" {
    defaults = {
      arn = "arn:aws:sns:us-east-1:123456789012:fiapx-topico"
    }
  }
}

run "topicos_e_parametros" {
  command = apply

  assert {
    condition     = aws_sns_topic.video_eventos.name == "fiapx-video-eventos" && aws_sns_topic.processamento_eventos.name == "fiapx-processamento-eventos"
    error_message = "Nomes dos 2 tópicos."
  }

  assert {
    condition     = aws_sns_topic.video_eventos.fifo_topic != true && aws_sns_topic.processamento_eventos.fifo_topic != true
    error_message = "Tópicos Standard."
  }

  assert {
    condition     = aws_ssm_parameter.video_eventos_arn.name == "/fiapx/mensageria/video-eventos-arn" && aws_ssm_parameter.video_eventos_arn.insecure_value == aws_sns_topic.video_eventos.arn
    error_message = "Parâmetro do tópico de vídeo."
  }

  assert {
    condition     = aws_ssm_parameter.processamento_eventos_arn.name == "/fiapx/mensageria/processamento-eventos-arn" && aws_ssm_parameter.processamento_eventos_arn.insecure_value == aws_sns_topic.processamento_eventos.arn
    error_message = "Parâmetro do tópico de processamento."
  }
}
