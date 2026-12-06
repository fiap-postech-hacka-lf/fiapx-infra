mock_provider "aws" {}

override_data {
  target = data.aws_ssm_parameter.nlb_dns
  values = {
    insecure_value = "fiapx-nlb-exemplo.elb.us-east-1.amazonaws.com"
  }
}

override_data {
  target = data.aws_ssm_parameter.issuer
  values = {
    insecure_value = "https://cognito-idp.us-east-1.amazonaws.com/us-east-1_EXEMPLO"
  }
}

override_data {
  target = data.aws_ssm_parameter.client_id_frontend
  values = {
    insecure_value = "clientfrontend123"
  }
}

override_data {
  target = data.aws_ssm_parameter.client_id_testes
  values = {
    insecure_value = "clienttestes456"
  }
}

run "authorizer" {
  command = plan

  assert {
    condition     = aws_apigatewayv2_api.this.name == "fiapx-api" && aws_apigatewayv2_api.this.protocol_type == "HTTP"
    error_message = "HTTP API fiapx-api."
  }

  assert {
    condition     = aws_apigatewayv2_authorizer.cognito.authorizer_type == "JWT" && aws_apigatewayv2_authorizer.cognito.name == "fiapx-cognito"
    error_message = "Authorizer JWT fiapx-cognito."
  }

  assert {
    condition     = aws_apigatewayv2_authorizer.cognito.jwt_configuration[0].issuer == "https://cognito-idp.us-east-1.amazonaws.com/us-east-1_EXEMPLO"
    error_message = "Issuer vindo do SSM."
  }

  assert {
    condition     = aws_apigatewayv2_authorizer.cognito.jwt_configuration[0].audience == toset(["clientfrontend123", "clienttestes456"])
    error_message = "Audience com os 2 clients."
  }

  assert {
    condition     = aws_apigatewayv2_authorizer.cognito.identity_sources == toset(["$request.header.Authorization"])
    error_message = "O token vem do cabeçalho Authorization."
  }
}

run "rotas" {
  command = plan

  assert {
    condition = alltrue([
      for r in [aws_apigatewayv2_route.upload, aws_apigatewayv2_route.api] :
      r.authorization_type == "JWT" && r.authorization_scopes == toset(["aws.cognito.signin.user.admin"])
    ])
    error_message = "POST /api/videos e ANY /api/{proxy+} com JWT e o escopo do access token."
  }

  assert {
    condition     = aws_apigatewayv2_route.upload.route_key == "POST /api/videos" && aws_apigatewayv2_route.api.route_key == "ANY /api/{proxy+}"
    error_message = "Chaves das rotas protegidas."
  }

  assert {
    condition = alltrue([
      for r in [aws_apigatewayv2_route.raiz, aws_apigatewayv2_route.publica] :
      r.authorization_type == "NONE"
    ]) && aws_apigatewayv2_route.raiz.route_key == "GET /" && aws_apigatewayv2_route.publica.route_key == "ANY /{proxy+}"
    error_message = "GET / e ANY /{proxy+} públicas, sem authorizer."
  }
}

run "integracao" {
  command = plan

  assert {
    condition     = aws_apigatewayv2_integration.nlb.integration_type == "HTTP_PROXY" && aws_apigatewayv2_integration.nlb.integration_uri == "http://fiapx-nlb-exemplo.elb.us-east-1.amazonaws.com"
    error_message = "Integração HTTP_PROXY para http://<nlb-dns>."
  }

  assert {
    condition     = aws_apigatewayv2_integration.nlb.timeout_milliseconds == 29000 && aws_apigatewayv2_integration.nlb.request_parameters["overwrite:header.x-correlation-id"] == "$context.requestId" && aws_apigatewayv2_integration.nlb.request_parameters["overwrite:path"] == "$request.path"
    error_message = "Timeout de 29 s, caminho e x-correlation-id."
  }
}

run "stage_e_parametros" {
  command = plan

  assert {
    condition     = aws_apigatewayv2_stage.default.name == "$default" && aws_apigatewayv2_stage.default.auto_deploy
    error_message = "Stage $default com auto_deploy."
  }

  assert {
    condition     = aws_apigatewayv2_stage.default.default_route_settings[0].throttling_rate_limit == 50 && aws_apigatewayv2_stage.default.default_route_settings[0].throttling_burst_limit == 100
    error_message = "Throttling do stage: 50 req/s, rajada 100."
  }

  assert {
    condition     = one(aws_apigatewayv2_stage.default.route_settings).route_key == "POST /api/videos" && one(aws_apigatewayv2_stage.default.route_settings).throttling_rate_limit == 10 && one(aws_apigatewayv2_stage.default.route_settings).throttling_burst_limit == 50
    error_message = "Throttling de POST /api/videos: 10 req/s, rajada 50 (RP10)."
  }

  assert {
    condition     = aws_cloudwatch_log_group.api.name == "/aws/apigateway/fiapx-api" && aws_cloudwatch_log_group.api.retention_in_days == 7
    error_message = "Log group de 7 dias."
  }

  assert {
    condition     = aws_ssm_parameter.api_url.name == "/fiapx/borda/api-url" && aws_ssm_parameter.api_id.name == "/fiapx/borda/api-id"
    error_message = "Os 2 parâmetros /fiapx/borda/*."
  }
}
