variable "aws_region" {
  description = "Região da AWS"
  type        = string
  default     = "us-east-1"
}

variable "origem_cors" {
  description = "Origem da página de teste"
  type        = string
  default     = "http://localhost:5173"
}
