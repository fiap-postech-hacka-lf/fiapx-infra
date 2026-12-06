output "user_pool_id" {
  description = "ID do user pool"
  value       = aws_cognito_user_pool.this.id
}

output "issuer" {
  description = "Issuer dos tokens (COGNITO_ISSUER)"
  value       = local.issuer
}

output "client_id_frontend" {
  description = "App client do frontend (SRP)"
  value       = aws_cognito_user_pool_client.frontend.id
}

output "client_id_testes" {
  description = "App client de testes (USER_PASSWORD_AUTH)"
  value       = aws_cognito_user_pool_client.testes.id
}
