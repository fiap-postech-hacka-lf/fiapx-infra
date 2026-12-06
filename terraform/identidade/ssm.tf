locals {
  issuer = "https://cognito-idp.${var.aws_region}.amazonaws.com/${aws_cognito_user_pool.this.id}"

  parametros = {
    "user-pool-id"       = aws_cognito_user_pool.this.id
    "issuer"             = local.issuer
    "client-id-frontend" = aws_cognito_user_pool_client.frontend.id
    "client-id-testes"   = aws_cognito_user_pool_client.testes.id
  }
}

resource "aws_ssm_parameter" "identidade" {
  for_each = local.parametros

  name           = "/fiapx/identidade/${each.key}"
  type           = "String"
  insecure_value = each.value

  lifecycle {
    prevent_destroy = true
  }
}
