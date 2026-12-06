#!/usr/bin/env bash
# PoC do SMTP (T3.11, J2): envia um e-mail de um pod para <base>+fiapx-poc@..., pela 587
# (STARTTLS) e, se falhar, pela 465. Lê o secret fiapx-notificacao-smtp e o passa ao cluster
# pela entrada padrão. O Secret do K8s e o pod são apagados no fim.
set -euo pipefail

export AWS_DEFAULT_REGION="${AWS_REGION:-us-east-1}"
NS=fiapx-poc
BASE=$(grep -E '^FIAPX_EMAIL_BASE=' "${AMBIENTE_ENV:-$HOME/.config/fiapx/ambiente.env}" | tail -n1 | cut -d= -f2- | tr -d '"'"'"'[:space:]')
[[ "$BASE" == *@* ]] || { echo "FIAPX_EMAIL_BASE ausente" >&2; exit 1; }
DESTINO="${BASE%@*}+fiapx-poc@${BASE#*@}"

limpar() { kubectl delete pod/poc-smtp secret/poc-smtp -n "$NS" --ignore-not-found --wait=false > /dev/null 2>&1 || true; }
trap limpar EXIT

kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f - > /dev/null
limpar
kubectl wait pod/poc-smtp -n "$NS" --for=delete --timeout=60s > /dev/null 2>&1 || true
aws secretsmanager get-secret-value --secret-id fiapx-notificacao-smtp --query SecretString --output text \
  | jq --arg ns "$NS" '{apiVersion: "v1", kind: "Secret", metadata: {name: "poc-smtp", namespace: $ns}, stringData: .}' \
  | kubectl create -f - > /dev/null

kubectl apply -n "$NS" -f - > /dev/null <<YAML
apiVersion: v1
kind: Pod
metadata: {name: poc-smtp}
spec:
  restartPolicy: Never
  containers:
    - name: curl
      image: curlimages/curl:8.17.0
      env: [{name: DESTINO, value: "$DESTINO"}]
      envFrom: [{secretRef: {name: poc-smtp}}]
      resources: {requests: {cpu: 10m, memory: 16Mi}}
      command: [sh, -c]
      args:
        - |
          umask 077
          printf 'user = "%s:%s"\n' "\$usuario" "\$senha" > /tmp/auth
          enviar() {
            assunto=\$(printf 'PoC SMTP: notificação de processamento (porta %s)' "\$1" | base64 | tr -d '\n')
            {
              printf 'From: FIAP X <%s>\r\nTo: <%s>\r\n' "\$remetente" "\$DESTINO"
              printf 'Subject: =?UTF-8?B?%s?=\r\nDate: %s\r\n' "\$assunto" "\$(date -R)"
              printf 'MIME-Version: 1.0\r\nContent-Type: text/plain; charset=UTF-8\r\n\r\n'
              printf 'Olá! Mensagem de teste enviada de um pod do EKS em %s.\r\nAcentuação: ç ã é í õ ú.\r\n' "\$(date -u)"
            } > /tmp/mensagem
            curl -sS -K /tmp/auth --max-time 30 --ssl-reqd --url "\$2" --mail-from "\$remetente" \
              --mail-rcpt "\$DESTINO" --upload-file /tmp/mensagem -w "porta \$1: SMTP %{response_code} em %{time_total}s\n"
          }
          echo "envio em \$(date -u +%FT%TZ)"
          enviar 587 "smtp://\$host:587" || { echo "587 falhou, tentando 465"; enviar 465 "smtps://\$host:465"; }
YAML

rc=0
kubectl wait pod/poc-smtp -n "$NS" --for=jsonpath='{.status.phase}'=Succeeded --timeout=120s > /dev/null || rc=1
kubectl logs -n "$NS" poc-smtp || kubectl describe pod -n "$NS" poc-smtp | tail -n 15
echo "== Resultado: $([[ $rc == 0 ]] && echo PASS || echo FAIL). Confira a caixa (e o spam) da conta do projeto."
exit "$rc"
