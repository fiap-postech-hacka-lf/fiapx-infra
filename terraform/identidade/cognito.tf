resource "aws_cognito_user_pool" "this" {
  name = var.nome_pool

  username_attributes      = ["email"]
  auto_verified_attributes = ["email"]
  deletion_protection      = "ACTIVE"

  # Autocadastro liberado (RF01): o usuário se cadastra e confirma por código.
  admin_create_user_config {
    allow_admin_create_user_only = false
  }

  password_policy {
    minimum_length                   = 8
    require_uppercase                = true
    require_lowercase                = true
    require_numbers                  = true
    require_symbols                  = false
    temporary_password_validity_days = 7
  }

  account_recovery_setting {
    recovery_mechanism {
      name     = "verified_email"
      priority = 1
    }
  }

  # Limite de ~50 e-mails por dia: suficiente para cadastros manuais (usuários de
  # teste são criados com SUPPRESS, sem e-mail).
  email_configuration {
    email_sending_account = "COGNITO_DEFAULT"
  }

  verification_message_template {
    default_email_option = "CONFIRM_WITH_CODE"
    email_subject        = "FIAP X: seu código de verificação"
    email_message        = "Seu código de verificação do FIAP X é {####}."
  }

  # Só o e-mail: o nome não é usado.
  schema {
    name                = "email"
    attribute_data_type = "String"
    required            = true
    mutable             = true

    string_attribute_constraints {
      min_length = 0
      max_length = 2048
    }
  }

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_cognito_user_pool_client" "frontend" {
  name         = "fiapx-frontend"
  user_pool_id = aws_cognito_user_pool.this.id

  generate_secret               = false
  explicit_auth_flows           = ["ALLOW_USER_SRP_AUTH", "ALLOW_REFRESH_TOKEN_AUTH"]
  prevent_user_existence_errors = "ENABLED"
  enable_token_revocation       = true

  access_token_validity  = var.validade_token_minutos
  id_token_validity      = var.validade_token_minutos
  refresh_token_validity = var.validade_refresh_dias

  token_validity_units {
    access_token  = "minutes"
    id_token      = "minutes"
    refresh_token = "days"
  }
}

# Client de scripts, BDD na AWS e k6 (F3-g): único com USER_PASSWORD_AUTH.
resource "aws_cognito_user_pool_client" "testes" {
  name         = "fiapx-testes"
  user_pool_id = aws_cognito_user_pool.this.id

  generate_secret = false
  explicit_auth_flows = [
    "ALLOW_ADMIN_USER_PASSWORD_AUTH",
    "ALLOW_USER_PASSWORD_AUTH",
    "ALLOW_REFRESH_TOKEN_AUTH",
  ]
  prevent_user_existence_errors = "ENABLED"
  enable_token_revocation       = true

  access_token_validity  = var.validade_token_minutos
  id_token_validity      = var.validade_token_minutos
  refresh_token_validity = var.validade_refresh_dias

  token_validity_units {
    access_token  = "minutes"
    id_token      = "minutes"
    refresh_token = "days"
  }
}
