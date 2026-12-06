#!/usr/bin/env bash
# Imprime um access token RS256 de 1 hora no formato do Cognito, aceito pelos servicos no perfil local.
# Uso: ./gerar-token-dev.sh [sub]
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUB="${1:-00000000-0000-4000-8000-000000000001}"
[[ $# -le 1 && "$SUB" =~ ^[A-Za-z0-9-]{1,64}$ ]] || { echo "Uso: $0 [sub]  (letras, numeros e hifen)" >&2; exit 1; }
[[ -f "$DIR/dev-private.pem" ]] || "$DIR/gerar-chaves-dev.sh" >&2

b64() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }

agora=$(date +%s)
cabecalho=$(printf '{"alg":"RS256","typ":"JWT","kid":"fiapx-local-dev"}' | b64)
conteudo=$(printf '{"iss":"http://localhost/fiapx-local","sub":"%s","token_use":"access","client_id":"fiapx-local","iat":%d,"exp":%d}' \
  "$SUB" "$agora" "$((agora + 3600))" | b64)
assinatura=$(printf '%s.%s' "$cabecalho" "$conteudo" | openssl dgst -sha256 -sign "$DIR/dev-private.pem" -binary | b64)
printf '%s.%s.%s\n' "$cabecalho" "$conteudo" "$assinatura"
