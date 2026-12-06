#!/usr/bin/env bash
# PoC da URL pré-assinada, parte A por curl (itens 2, 4 e 5 e o preflight do CORS).
# O envio de 500 MB pelo navegador (itens 1 e 3) é manual: ver o README.
# Efeitos na AWS: envia objetos pequenos ao bucket da PoC e consome a fila fiapx-poc-uploads.
# Requer a stack poc/presign/terraform aplicada. Nenhuma URL é impressa.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export AWS_DEFAULT_REGION="${AWS_REGION:-us-east-1}"
ORIGEM=http://localhost:5173
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
rc=0

head -c 120M /dev/urandom > "$TMP/certo"
head -c 121M /dev/urandom > "$TMP/maior"
head -c 119M /dev/urandom > "$TMP/menor"
TAM=$(stat -c %s "$TMP/certo")
RODADA=$(date +%s)

url() { "$DIR/gerar-url.sh" "$@" | jq -r .url; }

# conferir <descrição> <esperado> <obtido>
conferir() {
  if [[ "$3" == "$2" ]]; then echo "PASS  $1: $3"; else echo "FAIL  $1: esperado $2, obtido $3"; rc=1; fi
}

# enviar_put <url> <arquivo> [cabeçalhos extras...]: imprime "<status> <Code do erro>"
enviar_put() {
  local destino="$1" arquivo="$2" status
  shift 2
  status=$(curl -s -o "$TMP/resposta" -w '%{http_code}' -X PUT -H 'Content-Type: video/mp4' "$@" \
    --upload-file "$arquivo" "$destino")
  echo "$status $(grep -o '<Code>[^<]*' "$TMP/resposta" | head -n1 | cut -c7-)" | sed 's/ $//'
}

echo "PoC da URL pré-assinada, parte A, $(date -u +%FT%TZ), arquivo de $TAM bytes"

echo "== CA02.7: PUT assinado para 120 MiB"
U=$(url put --chave "videos/$RODADA/a" --bytes "$TAM")
conferir "arquivo maior recusado" "403 SignatureDoesNotMatch" "$(enviar_put "$U" "$TMP/maior")"
conferir "arquivo menor recusado" "403 SignatureDoesNotMatch" "$(enviar_put "$U" "$TMP/menor")"
conferir "tamanho certo aceito" "200" "$(enviar_put "$U" "$TMP/certo")"
conferir "2º PUT sem If-None-Match sobrescreve" "200" "$(enviar_put "$U" "$TMP/certo")"

echo "== QF3-02: If-None-Match assinado"
U=$(url put --chave "videos/$RODADA/b" --bytes "$TAM" --if-none-match)
conferir "PUT sem o cabeçalho recusado" "403 SignatureDoesNotMatch" "$(enviar_put "$U" "$TMP/certo")"
conferir "1º PUT" "200" "$(enviar_put "$U" "$TMP/certo" -H 'If-None-Match: *')"
conferir "2º PUT com a mesma URL" "412 PreconditionFailed" "$(enviar_put "$U" "$TMP/certo" -H 'If-None-Match: *')"

echo "== POST com content-length-range [100 MiB, 120 MiB]"
POST=$("$DIR/gerar-url.sh" post --chave "videos/$RODADA/c" --bytes "$TAM" --minimo $((100 * 1048576)))
enviar_post() {
  local args=() par status
  while IFS= read -r par; do args+=(--form-string "$par"); done \
    < <(jq -r '.fields | to_entries[] | "\(.key)=\(.value)"' <<< "$POST")
  status=$(curl -s -o "$TMP/resposta" -w '%{http_code}' "${args[@]}" -F "file=@$1" "$(jq -r .url <<< "$POST")")
  echo "$status $(grep -o '<Code>[^<]*' "$TMP/resposta" | head -n1 | cut -c7-)" | sed 's/ $//'
}
head -c 1M /dev/urandom > "$TMP/pequeno"
conferir "acima do máximo" "400 EntityTooLarge" "$(enviar_post "$TMP/maior")"
conferir "abaixo do mínimo" "400 EntityTooSmall" "$(enviar_post "$TMP/pequeno")"
conferir "dentro da faixa" "204" "$(enviar_post "$TMP/certo")"

echo "== CORS: preflight de $ORIGEM"
U=$(url put --chave "videos/$RODADA/d" --bytes "$TAM" --if-none-match)
preflight() {
  curl -s -o /dev/null -w '%{http_code}' -X OPTIONS -H "Origin: $1" \
    -H 'Access-Control-Request-Method: PUT' \
    -H 'Access-Control-Request-Headers: content-type,if-none-match' "$U"
}
conferir "origem permitida" "200" "$(preflight "$ORIGEM")"
conferir "origem de fora" "403" "$(preflight http://exemplo.invalid)"

echo "== QD-04: ObjectCreated na fila"
FILA=$(aws sqs get-queue-url --queue-name fiapx-poc-uploads --query QueueUrl --output text)
for _ in 1 2 3 4 5 6; do
  aws sqs receive-message --queue-url "$FILA" --max-number-of-messages 10 --wait-time-seconds 5 --output json > "$TMP/msg"
  [[ -s "$TMP/msg" ]] || continue
  jq -r '.Messages[]?.Body | fromjson
    | if .Records then .Records[] | "   \(.eventName) chave=\(.s3.object.key) tamanho=\(.s3.object.size)"
      else "   \(.Event)" end' "$TMP/msg"
  while IFS= read -r recibo; do
    aws sqs delete-message --queue-url "$FILA" --receipt-handle "$recibo"
  done < <(jq -r '.Messages[]?.ReceiptHandle' "$TMP/msg")
done

echo "== Resultado: $([[ $rc == 0 ]] && echo PASS || echo FAIL)"
exit "$rc"
