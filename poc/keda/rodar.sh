#!/usr/bin/env bash
# PoC do KEDA (T3.02, QF3-03): prova que o operador lê a fila SQS com a credencial do nó
# (LabRole pelo IMDS, hop limit 2) e escala um Deployment 0 -> 3 -> 0.
#
# Uso: poc/keda/rodar.sh [--plano-b] [--manter] [--limpar]
#   (sem argumentos)  plano A: TriggerAuthentication podIdentity.provider=aws, sem roleArn
#   --plano-b         TriggerAuthentication com secretTargetRef (3 chaves do Academy, do perfil local)
#   --manter          não remove o namespace e a fila no fim
#   --limpar          só remove o namespace fiapx-poc e a fila fiapx-poc-keda
# Efeitos na AWS: cria e remove a fila SQS fiapx-poc-keda. Requer kubectl apontando para o cluster.
# Saída: poc/keda/saida-j1.txt (sem credenciais). Variáveis: AWS_REGION (padrão us-east-1)
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export AWS_DEFAULT_REGION="${AWS_REGION:-us-east-1}"
NS=fiapx-poc
FILA=fiapx-poc-keda
PLANO_B=false
MANTER=false
SO_LIMPAR=false

for arg in "$@"; do
  case "$arg" in
    --plano-b) PLANO_B=true ;;
    --manter) MANTER=true ;;
    --limpar) SO_LIMPAR=true ;;
    -h|--help) sed -n '2,/^set -euo/p' "$0" | grep '^#' | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Argumento desconhecido: $arg" >&2; exit 1 ;;
  esac
done

limpar() {
  echo "== Limpeza: namespace $NS e fila $FILA"
  kubectl delete namespace "$NS" --ignore-not-found --wait=true || true
  local url
  url=$(aws sqs get-queue-url --queue-name "$FILA" --query QueueUrl --output text 2> /dev/null) || url=""
  [[ -z "$url" ]] || aws sqs delete-queue --queue-url "$url"
}

if $SO_LIMPAR; then limpar; exit 0; fi

exec > >(tee "$DIR/saida-j1.txt") 2>&1
echo "PoC do KEDA em $(date -u +%FT%TZ), plano $($PLANO_B && echo B || echo A), região $AWS_DEFAULT_REGION"
$MANTER || trap limpar EXIT

# Réplicas atuais do Deployment (0 se não houver campo).
replicas() { kubectl get deploy poc-consumidor -n "$NS" -o jsonpath='{.status.readyReplicas}' 2> /dev/null || true; }

# esperar <descrição> <timeout s> <operador de [[ ]]: -eq ou -ge> <valor>: sonda a cada 5 s.
esperar() {
  local desc="$1" limite="$2" op="$3" alvo="$4" inicio=$SECONDS r
  while ((SECONDS - inicio < limite)); do
    r=$(replicas); r=${r:-0}
    if test "$r" "$op" "$alvo"; then
      echo "   OK: $desc em $((SECONDS - inicio)) s (réplicas prontas: $r)"
      return 0
    fi
    sleep 5
  done
  echo "   FALHA: $desc não ocorreu em $limite s (réplicas prontas: ${r:-0})" >&2
  return 1
}

echo "== 1) Fila SQS $FILA"
URL=$(aws sqs create-queue --queue-name "$FILA" --query QueueUrl --output text)
echo "   $URL"

echo "== 2) Namespace, Deployment, TriggerAuthentication e ScaledObject"
kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -

if $PLANO_B; then
  # Credenciais do perfil local num Secret; o arquivo temporário é apagado em seguida.
  tmp=$(mktemp -d); trap 'rm -rf "$tmp"; $MANTER || limpar' EXIT; umask 077
  aws configure get aws_access_key_id | tr -d '\n' > "$tmp/AWS_ACCESS_KEY_ID"
  aws configure get aws_secret_access_key | tr -d '\n' > "$tmp/AWS_SECRET_ACCESS_KEY"
  aws configure get aws_session_token | tr -d '\n' > "$tmp/AWS_SESSION_TOKEN"
  kubectl create secret generic keda-aws -n "$NS" --from-file="$tmp" --dry-run=client -o yaml | kubectl apply -f - > /dev/null
  AUTH='  secretTargetRef:
    - {parameter: awsAccessKeyID, name: keda-aws, key: AWS_ACCESS_KEY_ID}
    - {parameter: awsSecretAccessKey, name: keda-aws, key: AWS_SECRET_ACCESS_KEY}
    - {parameter: awsSessionToken, name: keda-aws, key: AWS_SESSION_TOKEN}'
else
  AUTH='  podIdentity:
    provider: aws'
fi

kubectl apply -n "$NS" -f - <<YAML
apiVersion: apps/v1
kind: Deployment
metadata: {name: poc-consumidor}
spec:
  replicas: 0
  selector: {matchLabels: {app: poc-consumidor}}
  template:
    metadata: {labels: {app: poc-consumidor}}
    spec:
      containers:
        - name: dorme
          image: busybox:1.37
          command: [sleep, "3600"]
          resources: {requests: {cpu: 10m, memory: 8Mi}}
---
apiVersion: keda.sh/v1alpha1
kind: TriggerAuthentication
metadata: {name: poc-aws}
spec:
$AUTH
---
apiVersion: keda.sh/v1alpha1
kind: ScaledObject
metadata: {name: poc-consumidor}
spec:
  scaleTargetRef: {name: poc-consumidor}
  minReplicaCount: 0
  maxReplicaCount: 3
  pollingInterval: 10
  cooldownPeriod: 30
  triggers:
    - type: aws-sqs-queue
      authenticationRef: {name: poc-aws}
      metadata:
        queueURL: $URL
        queueLength: "1"
        awsRegion: $AWS_DEFAULT_REGION
YAML
kubectl wait scaledobject/poc-consumidor -n "$NS" --for=condition=Ready --timeout=60s

echo "== 3) Estado inicial (esperado: 0 réplicas)"
kubectl get scaledobject,hpa,deploy -n "$NS"
esperar "0 réplicas" 30 -eq 0

echo "== 4) 5 mensagens: 0 -> 3 em menos de 60 s"
for i in 1 2 3 4 5; do aws sqs send-message --queue-url "$URL" --message-body "poc-$i" --query MessageId --output text > /dev/null; done
rc=0
esperar "3 réplicas" 60 -ge 3 || rc=1
kubectl get scaledobject,hpa,deploy -n "$NS"

echo "== 5) Fila purgada: volta a 0 depois do cooldown"
aws sqs purge-queue --queue-url "$URL"
esperar "0 réplicas" 240 -eq 0 || rc=1
kubectl get scaledobject,hpa,deploy -n "$NS"

echo "== 6) Logs do operador (AccessDenied / erros de credencial)"
if kubectl logs -n keda deploy/keda-operator --since=15m | grep -Ei 'accessdenied|NoCredentialProviders|unauthorized|failed to'; then
  echo "   ATENÇÃO: há linhas acima" >&2
  rc=1
else
  echo "   sem AccessDenied nem erro de credencial"
fi

echo "== Resultado: $([[ $rc == 0 ]] && echo PASS || echo FAIL) (plano $($PLANO_B && echo B || echo A))"
exit "$rc"
