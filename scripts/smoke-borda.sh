#!/usr/bin/env bash
# Smoke da borda: verificações 5-11 do DoD da F3. API Gateway (JWT do Cognito) + NLB + Traefik
# + echo (whoami). Imprime PASS/FAIL. O corpo do whoami NUNCA é impresso: ele devolve o
# cabeçalho Authorization.
#
# Uso: scripts/smoke-borda.sh [--sem-throttling]
#   --sem-throttling: pula a verificação 10 (300 POST)
# Lê do SSM /fiapx/borda/api-url e /fiapx/cluster/nlb-dns. Os tokens vêm do token-teste.sh
# (usuário 01). O token "de outra chave" vem de local/jwt/gerar-token-dev.sh.
# Saída: 0 se tudo passar, 1 se alguma verificação falhar.
# Variáveis: AWS_REGION (padrão us-east-1)
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GERAR_TOKEN_DEV="$(dirname "$DIR")/local/jwt/gerar-token-dev.sh"
export AWS_DEFAULT_REGION="${AWS_REGION:-us-east-1}"
THROTTLING=true

for arg in "$@"; do
  case "$arg" in
    --sem-throttling) THROTTLING=false ;;
    -h|--help) sed -n '2,/^set -euo/p' "$0" | grep '^#' | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Argumento desconhecido: $arg" >&2; exit 1 ;;
  esac
done

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
umask 077

ssm() { aws ssm get-parameter --name "$1" --query Parameter.Value --output text; }

API=$(ssm /fiapx/borda/api-url)
API="${API%/}"
NLB=$(ssm /fiapx/cluster/nlb-dns)
TOKEN_ACCESS=$("$DIR/token-teste.sh" 01)
TOKEN_ID=$("$DIR/token-teste.sh" 01 --id)
TOKEN_OUTRA_CHAVE=$("$GERAR_TOKEN_DEV")

echo "API: $API"
echo "NLB: http://$NLB"
echo

FALHAS=0
pass() { printf 'PASS  %-4s %s (%s)\n' "$1" "$2" "$3"; }
fail() { printf 'FAIL  %-4s %s (%s)\n' "$1" "$2" "$3"; FALHAS=$((FALHAS + 1)); }

# requisitar <nome> <url> [args do curl...]: corpo e cabeçalhos em $TMP/<nome>.*; imprime o status.
requisitar() {
  local nome="$1" url="$2"
  shift 2
  curl --silent --show-error --max-time 20 --retry 3 --retry-delay 2 \
    --output "$TMP/$nome.corpo" --dump-header "$TMP/$nome.cab" --write-out '%{http_code}' \
    "$@" "$url" || true
}

# 5. Sem token: o API Gateway responde 401.
status=$(requisitar s5 "$API/api/echo")
if [[ "$status" == 401 ]]; then pass 5 "GET /api/echo sem token -> 401" "HTTP 401"; else fail 5 "GET /api/echo sem token -> 401" "obtido $status"; fi

# 6. Token assinado por outra chave (e com outro issuer): 401.
status=$(requisitar s6 "$API/api/echo" -H "Authorization: Bearer $TOKEN_OUTRA_CHAVE")
if [[ "$status" == 401 ]]; then pass 6 "token de outra chave -> 401" "HTTP 401"; else fail 6 "token de outra chave -> 401" "obtido $status"; fi

# 7. ID token: recusado na borda pelo escopo (F3-h). 401/403 passam; 200 é falha de segurança.
status=$(requisitar s7 "$API/api/echo" -H "Authorization: Bearer $TOKEN_ID")
if [[ "$status" == 401 || "$status" == 403 ]]; then
  pass 7 "ID token -> recusado na borda" "HTTP $status"
else
  fail 7 "ID token -> recusado na borda (401/403)" "obtido $status; se 200, o escopo da rota não foi aplicado"
fi

# 8. Access token: 200 do whoami, com o X-Correlation-Id igual ao requestId do API Gateway.
status=$(requisitar s8 "$API/api/echo" -H "Authorization: Bearer $TOKEN_ACCESS")
request_id=$(grep -i '^apigw-requestid:' "$TMP/s8.cab" | awk '{print $2}' | tr -d '\r' || true)
if [[ "$status" != 200 ]]; then
  fail 8 "access token -> 200 do whoami" "obtido $status"
elif [[ -z "$request_id" ]] || ! grep -qiF "X-Correlation-Id: $request_id" "$TMP/s8.corpo"; then
  fail 8 "access token -> 200 com x-correlation-id = requestId" "requestId ${request_id:-ausente} não encontrado no echo"
else
  pass 8 "access token -> 200 do whoami com x-correlation-id = requestId" "HTTP 200"
fi

# 9. Rota pública: a resposta é do Traefik (404 em texto), e não do API Gateway (404 em JSON).
status=$(requisitar s9 "$API/")
if [[ "$status" == 404 ]] && grep -q '^404 page not found' "$TMP/s9.corpo"; then
  pass 9 "GET / sem token -> 404 do Traefik (chegou ao cluster)" "HTTP 404"
else
  fail 9 "GET / sem token -> 404 do Traefik" "obtido $status: $(head -c 120 "$TMP/s9.corpo")"
fi

# 10. Throttling de POST /api/videos (RP10): 300 em paralelo (100 por vez) com token válido, pelo menos um 429.
if $THROTTLING; then
  seq 1 300 | xargs -P 100 -I{} curl --silent --output /dev/null --max-time 20 --write-out '%{http_code}\n' \
    -X POST -H "Authorization: Bearer $TOKEN_ACCESS" "$API/api/videos" > "$TMP/s10.codigos" || true
  n429=$(grep -c '^429$' "$TMP/s10.codigos" || true)
  resumo=$(sort "$TMP/s10.codigos" | uniq -c | awk '{printf "%s×%s ", $1, $2}')
  if [[ "$n429" -ge 1 ]]; then pass 10 "300 POST /api/videos em paralelo -> pelo menos um 429" "$resumo"; else fail 10 "300 POST /api/videos em paralelo -> pelo menos um 429" "$resumo"; fi
else
  echo "SKIP  10   throttling (--sem-throttling)"
fi

# 11. NLB direto, sem token: 200 do whoami (risco aceito, ADR-H-04).
status=$(requisitar s11 "http://$NLB/api/echo")
if [[ "$status" == 200 ]]; then pass 11 "NLB direto sem token -> 200 (risco aceito, ADR-H-04)" "HTTP 200"; else fail 11 "NLB direto sem token -> 200" "obtido $status"; fi

echo
if [[ "$FALHAS" -eq 0 ]]; then
  echo "Smoke da borda: tudo OK."
  exit 0
fi
echo "Smoke da borda: $FALHAS falha(s)."
exit 1
