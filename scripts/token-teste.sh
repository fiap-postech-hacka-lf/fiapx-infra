#!/usr/bin/env bash
# Imprime SÓ o access token (ou o ID token, com --id) de um usuário de teste, para curl e smoke.
#
# Uso: scripts/token-teste.sh [NN] [--id]
#   NN     número do usuário de teste (padrão 01)
#   --id   imprime o ID token em vez do access token
# Usa o client fiapx-testes (ADMIN_USER_PASSWORD_AUTH) e a senha do secret fiapx-usuarios-teste.
# Variáveis: AWS_REGION (padrão us-east-1), AMBIENTE_ENV (padrão ~/.config/fiapx/ambiente.env)
set -euo pipefail

REGIAO="${AWS_REGION:-us-east-1}"
ARQUIVO_ENV="${AMBIENTE_ENV:-$HOME/.config/fiapx/ambiente.env}"
NN="01"
CAMPO="AccessToken"

for arg in "$@"; do
  case "$arg" in
    --id) CAMPO="IdToken" ;;
    -h|--help) sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    [0-9]|[0-9][0-9]) NN="$(printf '%02d' "$((10#$arg))")" ;;
    *) echo "Argumento desconhecido: $arg" >&2; exit 1 ;;
  esac
done

[[ -r "$ARQUIVO_ENV" ]] || { echo "Arquivo $ARQUIVO_ENV não encontrado" >&2; exit 1; }
EMAIL_BASE="$(grep -E '^FIAPX_EMAIL_BASE=' "$ARQUIVO_ENV" | tail -n1 | cut -d= -f2- | tr -d '"'"'"'[:space:]')"
[[ "$EMAIL_BASE" == *@* ]] || { echo "FIAPX_EMAIL_BASE ausente ou inválido em $ARQUIVO_ENV" >&2; exit 1; }
EMAIL="${EMAIL_BASE%@*}+fiapx-t${NN}@${EMAIL_BASE#*@}"

export AWS_DEFAULT_REGION="$REGIAO"
POOL_ID="$(aws ssm get-parameter --name /fiapx/identidade/user-pool-id --query Parameter.Value --output text)"
CLIENT_ID="$(aws ssm get-parameter --name /fiapx/identidade/client-id-testes --query Parameter.Value --output text)"
SENHA="$(aws secretsmanager get-secret-value --secret-id fiapx-usuarios-teste --query SecretString --output text | jq -r .senha)"

# A senha vai por um arquivo temporário 0600, nunca como argumento (aparece no ps).
# O aws lê o --cli-input-json duas vezes: stdin não serve.
TMP_JSON="$(umask 077 && mktemp)"
trap 'rm -f "$TMP_JSON"' EXIT
jq -n --arg pool "$POOL_ID" --arg client "$CLIENT_ID" --arg u "$EMAIL" --arg s "$SENHA" \
  '{UserPoolId: $pool, ClientId: $client, AuthFlow: "ADMIN_USER_PASSWORD_AUTH", AuthParameters: {USERNAME: $u, PASSWORD: $s}}' > "$TMP_JSON"
aws cognito-idp admin-initiate-auth --cli-input-json "file://$TMP_JSON" \
  --query "AuthenticationResult.${CAMPO}" --output text
