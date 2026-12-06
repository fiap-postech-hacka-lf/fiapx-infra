resource "aws_cloudwatch_log_group" "api" {
  name              = "/aws/apigateway/fiapx-api"
  retention_in_days = 7

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.this.id
  name        = "$default"
  auto_deploy = true

  default_route_settings {
    throttling_rate_limit  = var.throttling_rate
    throttling_burst_limit = var.throttling_burst
  }

  # RP10: o upload tem limite próprio, mais baixo que o do resto da API.
  route_settings {
    route_key              = aws_apigatewayv2_route.upload.route_key
    throttling_rate_limit  = var.upload_throttling_rate
    throttling_burst_limit = var.upload_throttling_burst
  }

  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.api.arn
    format = jsonencode({
      requestId               = "$context.requestId"
      requestTime             = "$context.requestTime"
      httpMethod              = "$context.httpMethod"
      path                    = "$context.path"
      routeKey                = "$context.routeKey"
      status                  = "$context.status"
      authorizerError         = "$context.authorizer.error"
      integrationErrorMessage = "$context.integrationErrorMessage"
      integrationLatency      = "$context.integrationLatency"
      responseLatency         = "$context.responseLatency"
    })
  }

  lifecycle {
    prevent_destroy = true
  }
}
