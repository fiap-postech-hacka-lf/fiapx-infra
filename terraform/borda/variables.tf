variable "aws_region" {
  description = "Região da AWS"
  type        = string
  default     = "us-east-1"
}

variable "escopo_protegido" {
  description = "Escopo exigido nas rotas protegidas: só o access token do Cognito o tem, então o ID token é recusado na borda (F3-h)"
  type        = string
  default     = "aws.cognito.signin.user.admin"
}

variable "throttling_rate" {
  description = "Requisições por segundo, padrão do stage"
  type        = number
  default     = 50
}

variable "throttling_burst" {
  description = "Rajada, padrão do stage"
  type        = number
  default     = 100
}

variable "upload_throttling_rate" {
  description = "Requisições por segundo de POST /api/videos (RP10)"
  type        = number
  default     = 10
}

variable "upload_throttling_burst" {
  description = "Rajada de POST /api/videos (RP10)"
  type        = number
  default     = 50
}
