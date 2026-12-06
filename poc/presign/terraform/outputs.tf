output "bucket" {
  value = local.bucket
}

output "fila_url" {
  value = aws_sqs_queue.uploads.id
}
