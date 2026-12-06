mock_provider "aws" {}

run "pool" {
  assert {
    condition     = aws_cognito_user_pool.this.name == "fiapx-usuarios"
    error_message = "O nome do pool deve ser fiapx-usuarios."
  }
  assert {
    condition     = aws_cognito_user_pool.this.deletion_protection == "ACTIVE"
    error_message = "O pool deve ter deletion_protection ACTIVE."
  }
  assert {
    condition     = aws_cognito_user_pool.this.username_attributes == toset(["email"])
    error_message = "O login deve ser por e-mail."
  }
  assert {
    condition     = aws_cognito_user_pool.this.admin_create_user_config[0].allow_admin_create_user_only == false
    error_message = "O autocadastro deve estar liberado."
  }
}

run "politica_de_senha" {
  assert {
    condition = (
      aws_cognito_user_pool.this.password_policy[0].minimum_length == 8 &&
      aws_cognito_user_pool.this.password_policy[0].require_uppercase &&
      aws_cognito_user_pool.this.password_policy[0].require_lowercase &&
      aws_cognito_user_pool.this.password_policy[0].require_numbers &&
      !aws_cognito_user_pool.this.password_policy[0].require_symbols
    )
    error_message = "Senha: mínimo 8, maiúscula, minúscula e número; símbolo opcional."
  }
}

run "clients_sem_secret" {
  assert {
    condition     = aws_cognito_user_pool_client.frontend.generate_secret == false && aws_cognito_user_pool_client.testes.generate_secret == false
    error_message = "Nenhum client pode ter secret."
  }
}

run "fluxos_do_frontend" {
  assert {
    condition     = aws_cognito_user_pool_client.frontend.explicit_auth_flows == toset(["ALLOW_USER_SRP_AUTH", "ALLOW_REFRESH_TOKEN_AUTH"])
    error_message = "O frontend só pode ter SRP e refresh (sem USER_PASSWORD_AUTH)."
  }
}

run "fluxos_dos_testes" {
  assert {
    condition = aws_cognito_user_pool_client.testes.explicit_auth_flows == toset([
      "ALLOW_ADMIN_USER_PASSWORD_AUTH", "ALLOW_USER_PASSWORD_AUTH", "ALLOW_REFRESH_TOKEN_AUTH",
    ])
    error_message = "O client de testes deve ter admin/user password e refresh."
  }
}

run "validade_dos_tokens" {
  assert {
    condition = alltrue([
      for c in [aws_cognito_user_pool_client.frontend, aws_cognito_user_pool_client.testes] :
      c.access_token_validity == 60 && c.id_token_validity == 60 && c.refresh_token_validity == 7
    ])
    error_message = "Access e ID token de 60 min; refresh de 7 dias."
  }
}

run "issuer_e_parametros" {
  assert {
    condition     = output.issuer == "https://cognito-idp.us-east-1.amazonaws.com/${aws_cognito_user_pool.this.id}"
    error_message = "O issuer deve ser montado a partir da região e do pool."
  }
  assert {
    condition = toset(keys(aws_ssm_parameter.identidade)) == toset([
      "user-pool-id", "issuer", "client-id-frontend", "client-id-testes",
    ])
    error_message = "Devem existir exatamente os 4 parâmetros /fiapx/identidade/*."
  }
  assert {
    condition     = aws_ssm_parameter.identidade["issuer"].name == "/fiapx/identidade/issuer"
    error_message = "Nome do parâmetro do issuer incorreto."
  }
}
