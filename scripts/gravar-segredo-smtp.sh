#!/usr/bin/env bash
# Grava o secret persistente fiapx-notificacao-smtp (host, porta, usuario, senha, remetente).
# Usuário e senha de app são lidos pela entrada padrão, sem eco: nada vai para argumento de
# processo, histórico do shell ou state do Terraform (F3-d).
#
# Uso: scripts/gravar-segredo-smtp.sh
# Variáveis: AWS_REGION (padrão us-east-1)
set -euo pipefail

export AWS_DEFAULT_REGION="${AWS_REGION:-us-east-1}"
SECRET=fiapx-notificacao-smtp

aws sts get-caller-identity > /dev/null 2>&1 \
  || { echo "Credenciais AWS inválidas ou expiradas: reinicie o Learner Lab" >&2; exit 1; }

read -rp "Conta do Gmail do projeto: " usuario
read -rsp "Senha de app (16 letras): " senha
echo
senha="${senha//[[:space:]]/}"
[[ "$usuario" == *@* ]] || { echo "Endereço inválido" >&2; exit 1; }
[[ ${#senha} -eq 16 ]] || { echo "A senha de app tem 16 letras (li ${#senha})" >&2; exit 1; }

corpo() {
  U="$usuario" S="$senha" jq -n \
    '{host: "smtp.gmail.com", porta: "587", usuario: env.U, senha: env.S, remetente: env.U}'
}

if aws secretsmanager describe-secret --secret-id "$SECRET" > /dev/null 2>&1; then
  corpo | aws secretsmanager put-secret-value --secret-id "$SECRET" --secret-string file:///dev/stdin > /dev/null
  echo "Secret $SECRET atualizado"
else
  corpo | aws secretsmanager create-secret --name "$SECRET" --description "SMTP da Notificação do FIAP X" \
    --secret-string file:///dev/stdin > /dev/null
  echo "Secret $SECRET criado"
fi
