variable "aws_region" {
  description = "Região da AWS"
  type        = string
  default     = "us-east-1"
}

variable "nome_pool" {
  description = "Nome do user pool"
  type        = string
  default     = "fiapx-usuarios"
}

variable "validade_token_minutos" {
  description = "Validade do access e do ID token, em minutos"
  type        = number
  default     = 60
}

variable "validade_refresh_dias" {
  description = "Validade do refresh token, em dias"
  type        = number
  default     = 7
}
