output "api_url" {
  description = "URL base da API (fixa até a entrega)"
  value       = aws_apigatewayv2_api.this.api_endpoint
}

output "api_id" {
  description = "ID do HTTP API"
  value       = aws_apigatewayv2_api.this.id
}
