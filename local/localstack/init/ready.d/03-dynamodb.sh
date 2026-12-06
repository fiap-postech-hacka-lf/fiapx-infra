#!/bin/bash
# Registro de notificacoes (fiapx-arquitetura, docs/discovery/modelo-de-dados.md, secao 3).
set -euo pipefail

TABELA=fiapx-notificacoes

if ! awslocal dynamodb describe-table --table-name "$TABELA" > /dev/null 2>&1; then
  awslocal dynamodb create-table --table-name "$TABELA" \
    --attribute-definitions AttributeName=messageId,AttributeType=S \
    --key-schema AttributeName=messageId,KeyType=HASH \
    --billing-mode PAY_PER_REQUEST > /dev/null
  awslocal dynamodb wait table-exists --table-name "$TABELA"
  awslocal dynamodb update-time-to-live --table-name "$TABELA" \
    --time-to-live-specification "Enabled=true,AttributeName=expiraEm" > /dev/null
fi
