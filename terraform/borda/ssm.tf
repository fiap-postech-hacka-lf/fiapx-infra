resource "aws_ssm_parameter" "api_url" {
  name           = "/fiapx/borda/api-url"
  type           = "String"
  insecure_value = aws_apigatewayv2_api.this.api_endpoint
}

resource "aws_ssm_parameter" "api_id" {
  name           = "/fiapx/borda/api-id"
  type           = "String"
  insecure_value = aws_apigatewayv2_api.this.id
}
