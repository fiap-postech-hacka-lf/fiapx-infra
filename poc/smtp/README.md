# PoC do SMTP (T3.11)

1. Conta dedicada com 2 etapas → senha de app → `scripts/gravar-segredo-smtp.sh` (secret persistente `fiapx-notificacao-smtp`).
2. Com o cluster ligado: `poc/smtp/rodar.sh`.

## Resultado (2026-12-06)
- Pod no EKS, `smtp.gmail.com:587` com STARTTLS: resposta 250 em 2,7 s. A 465 e o plano B (QF3-05) não foram necessários.
- Recebido na caixa de entrada (não no spam) às 18h43, no mesmo minuto do envio, com acentos e remetente "FIAP X" corretos.
