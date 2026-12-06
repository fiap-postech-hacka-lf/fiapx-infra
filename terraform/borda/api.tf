# HTTP API pública -> NLB (HTTP) -> Traefik (ADR-H-04). Uma única integração HTTP_PROXY.
# O authorizer JWT nativo valida o token do Cognito; o HTTP API escolhe a rota mais
# específica, então as protegidas (/api/...) não pegam o que for público (GET / e o resto).
# Persistente (F3-a): a URL fica fixa até a entrega; a cada janela só muda o
# integration_uri (update in place), porque o NLB é novo.

locals {
  nlb_url = "http://${data.aws_ssm_parameter.nlb_dns.insecure_value}"

  audiences = [
    data.aws_ssm_parameter.client_id_frontend.insecure_value,
    data.aws_ssm_parameter.client_id_testes.insecure_value,
  ]
}

resource "aws_apigatewayv2_api" "this" {
  name          = "fiapx-api"
  protocol_type = "HTTP"
  description   = "Entrada pública do FIAP X (Hackathon SOAT Fase 5)"

  lifecycle {
    prevent_destroy = true
  }
}

# Para o access token (sem aud), o API Gateway confere o client_id contra a audience.
resource "aws_apigatewayv2_authorizer" "cognito" {
  api_id           = aws_apigatewayv2_api.this.id
  name             = "fiapx-cognito"
  authorizer_type  = "JWT"
  identity_sources = ["$request.header.Authorization"]

  jwt_configuration {
    issuer   = data.aws_ssm_parameter.issuer.insecure_value
    audience = local.audiences
  }
}

resource "aws_apigatewayv2_integration" "nlb" {
  api_id               = aws_apigatewayv2_api.this.id
  integration_type     = "HTTP_PROXY"
  integration_method   = "ANY"
  integration_uri      = local.nlb_url
  timeout_milliseconds = 29000

  request_parameters = {
    "overwrite:path"                    = "$request.path"
    "overwrite:header.x-correlation-id" = "$context.requestId"
  }
}

resource "aws_apigatewayv2_route" "upload" {
  api_id               = aws_apigatewayv2_api.this.id
  route_key            = "POST /api/videos"
  authorization_type   = "JWT"
  authorizer_id        = aws_apigatewayv2_authorizer.cognito.id
  authorization_scopes = [var.escopo_protegido]
  target               = "integrations/${aws_apigatewayv2_integration.nlb.id}"
}

resource "aws_apigatewayv2_route" "api" {
  api_id               = aws_apigatewayv2_api.this.id
  route_key            = "ANY /api/{proxy+}"
  authorization_type   = "JWT"
  authorizer_id        = aws_apigatewayv2_authorizer.cognito.id
  authorization_scopes = [var.escopo_protegido]
  target               = "integrations/${aws_apigatewayv2_integration.nlb.id}"
}

resource "aws_apigatewayv2_route" "raiz" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "GET /"
  authorization_type = "NONE"
  target             = "integrations/${aws_apigatewayv2_integration.nlb.id}"
}

resource "aws_apigatewayv2_route" "publica" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "ANY /{proxy+}"
  authorization_type = "NONE"
  target             = "integrations/${aws_apigatewayv2_integration.nlb.id}"
}
