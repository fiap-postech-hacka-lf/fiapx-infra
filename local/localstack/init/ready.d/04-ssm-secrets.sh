#!/bin/bash
# ARNs dos topicos no SSM e o secret do SMTP apontando para o Mailpit. A Notificacao roda fora
# do compose, entao o host e o localhost (porta publicada pelo Mailpit).
set -euo pipefail

for topico in video-eventos processamento-eventos; do
  arn=$(awslocal sns create-topic --name "fiapx-$topico" --query TopicArn --output text)
  awslocal ssm put-parameter --name "/fiapx/mensageria/$topico-arn" --type String --value "$arn" \
    --overwrite > /dev/null
done

SECRET=fiapx-notificacao-smtp
VALOR='{"host": "localhost", "port": 1025, "username": "", "password": ""}'
if awslocal secretsmanager describe-secret --secret-id "$SECRET" > /dev/null 2>&1; then
  awslocal secretsmanager put-secret-value --secret-id "$SECRET" --secret-string "$VALOR" > /dev/null
else
  awslocal secretsmanager create-secret --name "$SECRET" --secret-string "$VALOR" > /dev/null
fi
