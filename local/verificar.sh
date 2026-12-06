#!/usr/bin/env bash
# Confere o ambiente local depois do "docker compose up -d --wait". Sai com 1 na primeira falha.
# Rode com os servicos parados: um consumidor ligado levaria as mensagens de teste.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUCKET=fiapx-videos-000000000000
CONTA=arn:aws:sqs:us-east-1:000000000000
TOPICO=arn:aws:sns:us-east-1:000000000000

# </dev/null: sem isso o "exec -T" consome a entrada dos lacos "while read" e eles param na 1a volta
compose() { docker compose -f "$DIR/docker-compose.yml" "$@" < /dev/null; }
aws_local() { compose exec -T localstack awslocal "$@"; }
ok() { echo "OK    $*"; }
falhar() { echo "FALHA $*" >&2; exit 1; }
url_da_fila() { aws_local sqs get-queue-url --queue-name "$1" --query QueueUrl --output text 2> /dev/null; }

# receber <url>: ate 10 mensagens, em JSON; devolve as outras na hora (visibilidade 0 por quem chama)
receber() {
  local saida
  saida=$(aws_local sqs receive-message --queue-url "$1" --max-number-of-messages 10 \
    --wait-time-seconds 1 --visibility-timeout 30 --output json)
  printf '%s' "${saida:-{\}}"
}

apagar() { aws_local sqs delete-message --queue-url "$1" --receipt-handle "$2" > /dev/null; }
devolver() { aws_local sqs change-message-visibility --queue-url "$1" --receipt-handle "$2" --visibility-timeout 0 > /dev/null; }

# procurar <url> <trecho> <tentativas>: imprime o corpo da mensagem que contem o trecho e a apaga.
# Mensagens de outros testes voltam para a fila; o s3:TestEvent (aviso de configuracao) e descartado.
procurar() {
  local url="$1" trecho="$2" tentativas="$3" lote linha corpo recibo achado=""
  while ((tentativas-- > 0)) && [[ -z "$achado" ]]; do
    lote=$(receber "$url")
    while IFS= read -r linha; do
      [[ -n "$linha" ]] || continue
      corpo=$(jq -r .Body <<< "$linha")
      recibo=$(jq -r .ReceiptHandle <<< "$linha")
      if [[ "$corpo" == *"$trecho"* ]]; then
        achado="$corpo"
        apagar "$url" "$recibo"
      elif [[ "$corpo" == *'"s3:TestEvent"'* ]]; then
        apagar "$url" "$recibo"
      else
        devolver "$url" "$recibo"
      fi
    done <<< "$(jq -c '.Messages[]?' <<< "$lote")"
  done
  [[ -n "$achado" ]] || return 1
  printf '%s' "$achado"
}

command -v jq > /dev/null || falhar "jq nao encontrado"

# 1) Postgres e Mailpit
compose exec -T postgres-videos pg_isready -U postgres -d videos > /dev/null || falhar "Postgres nao responde"
ok "Postgres do Videos"
curl -fsS --max-time 5 http://localhost:8025/api/v1/info > /dev/null || falhar "API do Mailpit nao responde"
ok "Mailpit"

# 2) Recursos
for topico in fiapx-video-eventos fiapx-processamento-eventos; do
  aws_local sns get-topic-attributes --topic-arn "$TOPICO:$topico" > /dev/null 2>&1 || falhar "topico $topico"
  ok "topico $topico"
done

# fila visibilidade maxReceiveCount
while read -r fila visibilidade recebimentos; do
  url=$(url_da_fila "$fila") || falhar "fila $fila"
  url_da_fila "$fila-dlq" > /dev/null || falhar "DLQ $fila-dlq"
  atributos=$(aws_local sqs get-queue-attributes --queue-url "$url" --attribute-names All --output json)
  jq -e --arg v "$visibilidade" --argjson r "$recebimentos" --arg dlq "$CONTA:$fila-dlq" '
    .Attributes | .VisibilityTimeout == $v and (.RedrivePolicy | fromjson
      | (.maxReceiveCount | tonumber) == $r and .deadLetterTargetArn == $dlq)' <<< "$atributos" > /dev/null \
    || falhar "fila $fila com visibilidade ou redrive diferente do catalogo"
  ok "fila $fila (visibilidade ${visibilidade}s, DLQ apos $recebimentos)"
done <<'FILAS'
fiapx-processamento 300 3
fiapx-videos-resultados 60 5
fiapx-videos-uploads 60 3
fiapx-notificacao 60 3
FILAS

# topico fila tipos-esperados
while read -r topico fila tipos; do
  assinaturas=$(aws_local sns list-subscriptions-by-topic --topic-arn "$TOPICO:$topico" --output json)
  arn=$(jq -r --arg fila "$CONTA:$fila" '[.Subscriptions[] | select(.Endpoint == $fila)]
    | if length == 1 then .[0].SubscriptionArn else empty end' <<< "$assinaturas")
  [[ -n "$arn" ]] || falhar "assinatura unica de $fila em $topico"
  atributos=$(aws_local sns get-subscription-attributes --subscription-arn "$arn" --output json)
  jq -e --arg tipos "$tipos" '.Attributes | .RawMessageDelivery == "true"
    and (.FilterPolicy | fromjson | .type | sort | join(",")) == $tipos' <<< "$atributos" > /dev/null \
    || falhar "assinatura de $fila sem raw delivery ou com filtro diferente"
  ok "assinatura $topico -> $fila (raw, $tipos)"
done <<'ASSINATURAS'
fiapx-video-eventos fiapx-processamento VideoProntoParaProcessar
fiapx-video-eventos fiapx-notificacao VideoFalhou
fiapx-processamento-eventos fiapx-videos-resultados ProcessamentoConcluido,ProcessamentoFalhou,ProcessamentoIniciado
ASSINATURAS

aws_local s3api head-bucket --bucket "$BUCKET" > /dev/null 2>&1 || falhar "bucket $BUCKET"
aws_local s3api get-bucket-cors --bucket "$BUCKET" --output json \
  | jq -e '.CORSRules[0].AllowedOrigins == ["http://localhost:5173"]' > /dev/null || falhar "CORS do bucket"
aws_local s3api get-bucket-lifecycle-configuration --bucket "$BUCKET" --output json \
  | jq -e '[.Rules[] | select(.Expiration.Days == 7) | .Filter.Prefix] | sort == ["videos/", "zips/"]' > /dev/null \
  || falhar "lifecycle do bucket"
ok "bucket $BUCKET (CORS e expiracao em 7 dias)"

aws_local dynamodb describe-table --table-name fiapx-notificacoes > /dev/null 2>&1 || falhar "tabela fiapx-notificacoes"
ok "tabela fiapx-notificacoes"

for parametro in video-eventos-arn processamento-eventos-arn; do
  aws_local ssm get-parameter --name "/fiapx/mensageria/$parametro" > /dev/null 2>&1 || falhar "SSM $parametro"
  ok "SSM /fiapx/mensageria/$parametro"
done
aws_local secretsmanager describe-secret --secret-id fiapx-notificacao-smtp > /dev/null 2>&1 \
  || falhar "secret fiapx-notificacao-smtp"
ok "secret fiapx-notificacao-smtp"

# 3) Filtro das assinaturas
marca="verificar-$(date +%s)-$$"
corpo="{\"type\":\"VideoFalhou\",\"teste\":\"$marca\"}"
aws_local sns publish --topic-arn "$TOPICO:fiapx-video-eventos" --message "$corpo" \
  --message-attributes '{"type":{"DataType":"String","StringValue":"VideoFalhou"}}' > /dev/null
recebida=$(procurar "$(url_da_fila fiapx-notificacao)" "$marca" 10) || falhar "VideoFalhou nao chegou na fiapx-notificacao"
[[ "$recebida" == "$corpo" ]] || falhar "mensagem com embrulho SNS na fiapx-notificacao: $recebida"
ok "filtro: VideoFalhou chega sem embrulho na fiapx-notificacao"
if procurar "$(url_da_fila fiapx-processamento)" "$marca" 3 > /dev/null; then
  falhar "VideoFalhou chegou na fiapx-processamento"
fi
ok "filtro: VideoFalhou nao chega na fiapx-processamento"

# 4) S3 -> SQS
chave="videos/usuario-teste/$marca/original.mp4"
aws_local s3api put-object --bucket "$BUCKET" --key "$chave" --body /etc/hostname > /dev/null
evento=$(procurar "$(url_da_fila fiapx-videos-uploads)" "$marca" 10) || falhar "upload nao gerou aviso na fiapx-videos-uploads"
jq -e --arg chave "$chave" '.Records[0] | (.eventName | startswith("ObjectCreated:")) and .s3.object.key == $chave' \
  <<< "$evento" > /dev/null || falhar "aviso do S3 inesperado: $evento"
ok "S3 -> SQS: ObjectCreated na fiapx-videos-uploads"

# 5) Limpeza (as mensagens de teste ja foram apagadas)
aws_local s3api delete-object --bucket "$BUCKET" --key "$chave" > /dev/null
ok "ambiente local verificado"
