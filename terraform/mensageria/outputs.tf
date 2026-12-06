output "video_eventos_arn" {
  description = "ARN do tópico fiapx-video-eventos"
  value       = aws_sns_topic.video_eventos.arn
}

output "processamento_eventos_arn" {
  description = "ARN do tópico fiapx-processamento-eventos"
  value       = aws_sns_topic.processamento_eventos.arn
}
