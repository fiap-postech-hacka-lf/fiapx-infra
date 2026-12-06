#!/usr/bin/env bash
# Cria os usuários de teste no user pool fiapx-usuarios. Idempotente.
#
# Uso: scripts/seed-usuarios.sh [--quantidade N] [--dry-run]
#   --quantidade N   quantos usuários criar (padrão 3; a F8 usa 50)
#   --dry-run        só mostra o que faria, sem escrever na AWS
#
# Lê FIAPX_EMAIL_BASE (ex.: conta@gmail.com) de ~/.config/fiapx/ambiente.env e cria
# <conta>+fiapx-tNN@<domínio>. A senha única fica no secret fiapx-usuarios-teste
# (gerada aqui, se o secret não existir). Nenhuma senha é impressa.
# Variáveis: AWS_REGION (padrão us-east-1), AMBIENTE_ENV (padrão ~/.config/fiapx/ambiente.env)
set -euo pipefail

REGIAO="${AWS_REGION:-us-east-1}"
ARQUIVO_ENV="${AMBIENTE_ENV:-$HOME/.config/fiapx/ambiente.env}"
SECRET="fiapx-usuarios-teste"
QUANTIDADE=3
DRY_RUN=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --quantidade)
      [[ $# -ge 2 ]] || { echo "--quantidade exige um número" >&2; exit 1; }
      QUANTIDADE="$2"; shift 2 ;;
    --dry-run) DRY_RUN=true; shift ;;
    -h|--help) sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Argumento desconhecido: $1" >&2; exit 1 ;;
  esac
done
[[ "$QUANTIDADE" =~ ^[0-9]+$ && "$QUANTIDADE" -ge 1 && "$QUANTIDADE" -le 99 ]] \
  || { echo "--quantidade deve ser de 1 a 99" >&2; exit 1; }

[[ -r "$ARQUIVO_ENV" ]] || { echo "Arquivo $ARQUIVO_ENV não encontrado: crie com FIAPX_EMAIL_BASE=<conta>@gmail.com" >&2; exit 1; }
EMAIL_BASE="$(grep -E '^FIAPX_EMAIL_BASE=' "$ARQUIVO_ENV" | tail -n1 | cut -d= -f2- | tr -d '"'"'"'[:space:]')"
[[ "$EMAIL_BASE" == *@* ]] || { echo "FIAPX_EMAIL_BASE ausente ou inválido em $ARQUIVO_ENV" >&2; exit 1; }
USUARIO="${EMAIL_BASE%@*}"
DOMINIO="${EMAIL_BASE#*@}"

export AWS_DEFAULT_REGION="$REGIAO"
command -v aws >/dev/null || { echo "AWS CLI não encontrada" >&2; exit 1; }
aws sts get-caller-identity --query Account --output text >/dev/null 2>&1 \
  || { echo "Credenciais AWS inválidas ou expiradas: reinicie o Learner Lab e rode atualizar-credenciais.sh" >&2; exit 1; }

POOL_ID="$(aws ssm get-parameter --name /fiapx/identidade/user-pool-id --query Parameter.Value --output text 2>/dev/null)" \
  || { echo "Parâmetro /fiapx/identidade/user-pool-id ausente: aplique a stack identidade antes" >&2; exit 1; }

echo "== Pool $POOL_ID: $QUANTIDADE usuário(s) ${USUARIO}+fiapx-tNN@${DOMINIO}"

# Senha única: lê do secret ou gera uma aleatória (maiúscula, minúscula, número e símbolo).
if aws secretsmanager describe-secret --secret-id "$SECRET" >/dev/null 2>&1; then
  echo "   secret $SECRET já existe"
  SENHA="$(aws secretsmanager get-secret-value --secret-id "$SECRET" --query SecretString --output text | jq -r .senha)"
elif $DRY_RUN; then
  echo "   [dry-run] criaria o secret $SECRET com uma senha aleatória"
  SENHA="Dry-run-0"
else
  SENHA="Fx$(openssl rand -base64 18 | tr -dc 'A-Za-z0-9')9a!"
  jq -n --arg senha "$SENHA" '{senha: $senha}' \
    | aws secretsmanager create-secret --name "$SECRET" --description "Senha dos usuários de teste do FIAP X" \
        --secret-string file:///dev/stdin >/dev/null
  echo "   secret $SECRET criado"
fi

TMP_JSON="$(umask 077 && mktemp)"
trap 'rm -f "$TMP_JSON"' EXIT

for i in $(seq 1 "$QUANTIDADE"); do
  nn="$(printf '%02d' "$i")"
  email="${USUARIO}+fiapx-t${nn}@${DOMINIO}"
  if $DRY_RUN; then
    echo "   [dry-run] ${email}: admin-create-user (SUPPRESS, email_verified) + senha permanente"
    continue
  fi
  if aws cognito-idp admin-get-user --user-pool-id "$POOL_ID" --username "$email" >/dev/null 2>&1; then
    situacao="existente"
  else
    aws cognito-idp admin-create-user --user-pool-id "$POOL_ID" --username "$email" \
      --user-attributes "Name=email,Value=$email" "Name=email_verified,Value=true" \
      --message-action SUPPRESS >/dev/null
    situacao="criado"
  fi
  # A senha vai por um arquivo temporário 0600, nunca como argumento (aparece no ps).
  # O aws lê o --cli-input-json duas vezes: stdin não serve.
  jq -n --arg pool "$POOL_ID" --arg u "$email" --arg s "$SENHA" \
    '{UserPoolId: $pool, Username: $u, Password: $s, Permanent: true}' > "$TMP_JSON"
  aws cognito-idp admin-set-user-password --cli-input-json "file://$TMP_JSON"
  echo "   t${nn}: ${situacao}, senha garantida"
done
unset SENHA
