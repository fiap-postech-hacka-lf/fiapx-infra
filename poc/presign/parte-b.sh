#!/usr/bin/env bash
# PoC da URL pré-assinada, parte B (J2): a URL é gerada num pod, com a credencial da LabRole
# do nó, e usada do notebook em ~1, ~14 e ~16 min (HS-08). Dura cerca de 17 min.
# Efeitos: namespace fiapx-poc, um pod temporário e um objeto no bucket da PoC.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export AWS_DEFAULT_REGION="${AWS_REGION:-us-east-1}"
NS=fiapx-poc
BUCKET="fiapx-poc-$(aws sts get-caller-identity --query Account --output text)"
CHAVE="videos/parte-b/$(date +%s)"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"; kubectl delete pod poc-presign -n "$NS" --ignore-not-found --wait=false > /dev/null' EXIT

head -c 5M /dev/urandom > "$TMP/arquivo"
TAM=$(stat -c %s "$TMP/arquivo")

kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f - > /dev/null
kubectl create configmap poc-presign -n "$NS" --from-file="$DIR/gerar_url.py" --dry-run=client -o yaml \
  | kubectl apply -f - > /dev/null
kubectl delete pod poc-presign -n "$NS" --ignore-not-found > /dev/null
kubectl apply -n "$NS" -f - > /dev/null <<YAML
apiVersion: v1
kind: Pod
metadata: {name: poc-presign}
spec:
  restartPolicy: Never
  containers:
    - name: python
      image: python:3.12-slim
      command: [sh, -c, "pip install -q --no-cache-dir boto3 && touch /tmp/pronto && sleep 1800"]
      readinessProbe: {exec: {command: [test, -f, /tmp/pronto]}, periodSeconds: 3}
      resources: {requests: {cpu: 50m, memory: 128Mi}}
      volumeMounts: [{name: codigo, mountPath: /app}]
  volumes: [{name: codigo, configMap: {name: poc-presign}}]
YAML
kubectl wait pod/poc-presign -n "$NS" --for=condition=Ready --timeout=180s > /dev/null

no_pod() { kubectl exec -n "$NS" poc-presign -- python /app/gerar_url.py "$@" --bucket "$BUCKET" --chave "$CHAVE"; }
PUT=$(no_pod put --bytes "$TAM" --expira 900)
GET=$(no_pod get --expira 900)
INICIO=$SECONDS

echo "PoC da URL pré-assinada, parte B, $(date -u +%FT%TZ)"
echo "identidade no pod: $(kubectl exec -n "$NS" poc-presign -- python -c \
  'import boto3; print(boto3.client("sts").get_caller_identity()["Arn"].split(":")[-1].rsplit("/",1)[0])')"
echo "credencial do nó expira em: $(jq -r .credencial_expira <<< "$PUT") (URL: 900 s)"

rc=0
# medir <segundos desde a assinatura> <status esperado>
medir() {
  local alvo="$1" esperado="$2" falta put get
  falta=$((alvo - (SECONDS - INICIO)))
  ((falta <= 0)) || sleep "$falta"
  put=$(curl -s -o "$TMP/put" -w '%{http_code}' -X PUT -H 'Content-Type: video/mp4' \
    --upload-file "$TMP/arquivo" "$(jq -r .url <<< "$PUT")")
  get=$(curl -s -o "$TMP/get" -w '%{http_code}' "$(jq -r .url <<< "$GET")")
  echo "t=${alvo}s  PUT=$put  GET=$get  (esperado $esperado)$(grep -ho '<Message>[^<]*' "$TMP/put" | head -n1 | sed 's/<Message>/  /')"
  [[ "$put" == "$esperado" && "$get" == "$esperado" ]] || rc=1
}
medir 60 200
medir 840 200
medir 960 403

echo "== Resultado: $([[ $rc == 0 ]] && echo PASS || echo FAIL)"
exit "$rc"
