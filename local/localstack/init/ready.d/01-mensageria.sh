#!/bin/bash
# Topicos, filas, DLQs e assinaturas, com os nomes e valores do catalogo de eventos
# (fiapx-arquitetura, docs/contratos/eventos.md, secao 6). Pode rodar de novo sem duplicar nada.
set -euo pipefail

RETENCAO=1209600 # 14 dias

criar_topico() { awslocal sns create-topic --name "$1" --query TopicArn --output text; }

arn_da_fila() {
  awslocal sqs get-queue-attributes --queue-url "$1" --attribute-names QueueArn \
    --query Attributes.QueueArn --output text
}

# criar_fila <nome> <visibilidade-segundos> <maxReceiveCount>: cria a DLQ e a fila; imprime o ARN
criar_fila() {
  local nome="$1" visibilidade="$2" recebimentos="$3" dlq url atributos
  dlq=$(awslocal sqs create-queue --queue-name "$nome-dlq" \
    --attributes "MessageRetentionPeriod=$RETENCAO" --query QueueUrl --output text)
  atributos=$(python3 -c 'import json, sys
visibilidade, recebimentos, retencao, arn = sys.argv[1:]
print(json.dumps({
    "VisibilityTimeout": visibilidade,
    "MessageRetentionPeriod": retencao,
    "ReceiveMessageWaitTimeSeconds": "20",
    "RedrivePolicy": json.dumps({"deadLetterTargetArn": arn, "maxReceiveCount": recebimentos}),
}))' "$visibilidade" "$recebimentos" "$RETENCAO" "$(arn_da_fila "$dlq")")
  url=$(awslocal sqs create-queue --queue-name "$nome" --attributes "$atributos" --query QueueUrl --output text)
  arn_da_fila "$url"
}

# assinar <arn-do-topico> <arn-da-fila> <tipo>...: entrega raw, com filtro pelo atributo type
assinar() {
  local topico="$1" fila="$2" atributos
  shift 2
  atributos=$(python3 -c 'import json, sys
print(json.dumps({"RawMessageDelivery": "true", "FilterPolicy": json.dumps({"type": sys.argv[1:]})}))' "$@")
  awslocal sns subscribe --topic-arn "$topico" --protocol sqs --notification-endpoint "$fila" \
    --attributes "$atributos" > /dev/null
}

video_eventos=$(criar_topico fiapx-video-eventos)
processamento_eventos=$(criar_topico fiapx-processamento-eventos)

processamento=$(criar_fila fiapx-processamento 300 3)
resultados=$(criar_fila fiapx-videos-resultados 60 5)
criar_fila fiapx-videos-uploads 60 3 > /dev/null
notificacao=$(criar_fila fiapx-notificacao 60 3)

assinar "$video_eventos" "$processamento" VideoProntoParaProcessar
assinar "$video_eventos" "$notificacao" VideoFalhou
assinar "$processamento_eventos" "$resultados" ProcessamentoIniciado ProcessamentoConcluido ProcessamentoFalhou
