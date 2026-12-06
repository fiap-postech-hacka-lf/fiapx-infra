#!/usr/bin/env bash
# PoC do ffmpeg no EKS (J2): um Job por vídeo e, no fim, 2 Jobs de 5 min 1080p no mesmo nó.
# Efeitos: cria o ECR fiapx-poc, envia a imagem e os vídeos (prefixo ffmpeg/ do bucket da
# PoC) e usa o namespace fiapx-poc. Requer rodar-local.sh antes (imagem e vídeos).
# Uso: poc/ffmpeg/rodar-eks.sh [--limpar]
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export AWS_DEFAULT_REGION="${AWS_REGION:-us-east-1}"
NS=fiapx-poc
CONTA=$(aws sts get-caller-identity --query Account --output text)
BUCKET="fiapx-poc-$CONTA"
REGISTRO="$CONTA.dkr.ecr.$AWS_DEFAULT_REGION.amazonaws.com"
IMAGEM="$REGISTRO/fiapx-poc:ffmpeg"

if [[ "${1:-}" == "--limpar" ]]; then
  kubectl delete jobs -n "$NS" -l app=poc-ffmpeg --ignore-not-found
  aws ecr delete-repository --repository-name fiapx-poc --force > /dev/null 2>&1 || true
  exit 0
fi

aws ecr describe-repositories --repository-names fiapx-poc > /dev/null 2>&1 \
  || aws ecr create-repository --repository-name fiapx-poc > /dev/null
aws ecr get-login-password | docker login --username AWS --password-stdin "$REGISTRO" > /dev/null
docker tag fiapx-poc-ffmpeg:local "$IMAGEM"
docker push -q "$IMAGEM" > /dev/null
for v in 1min-720p 1min-1080p 5min-1080p 5min-4k; do
  aws s3 cp --only-show-errors "$DIR/videos/$v.mp4" "s3://$BUCKET/ffmpeg/$v.mp4"
done
kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f - > /dev/null
kubectl delete jobs -n "$NS" -l app=poc-ffmpeg --ignore-not-found > /dev/null

# criar_job <nome> <vídeo> [nó]
criar_job() {
  kubectl apply -n "$NS" -f - > /dev/null <<YAML
apiVersion: batch/v1
kind: Job
metadata: {name: $1, labels: {app: poc-ffmpeg}}
spec:
  backoffLimit: 0
  activeDeadlineSeconds: 1800
  template:
    metadata: {labels: {app: poc-ffmpeg}}
    spec:
      restartPolicy: Never
      ${3:+nodeSelector: {kubernetes.io/hostname: $3\}}
      securityContext: {fsGroup: 10001}
      initContainers:
        - name: baixar
          image: amazon/aws-cli:2.43.3
          args: [s3, cp, --only-show-errors, "s3://$BUCKET/ffmpeg/$2.mp4", "/dados/$2.mp4"]
          volumeMounts: [{name: dados, mountPath: /dados}]
      containers:
        - name: medir
          image: $IMAGEM
          imagePullPolicy: Always
          args: ["/dados/$2.mp4"]
          resources:
            requests: {cpu: 500m, memory: 1Gi}
            limits: {cpu: "2", memory: 3Gi}
          volumeMounts: [{name: dados, mountPath: /dados}]
      volumes: [{name: dados, emptyDir: {}}]
YAML
}

# acompanhar <job...>: amostra o kubectl top a cada 5 s até todos terminarem e imprime os logs.
acompanhar() {
  local job pendentes estado
  while :; do
    pendentes=0
    for job in "$@"; do
      estado=$(kubectl get job "$job" -n "$NS" -o jsonpath='{.status.conditions[?(@.status=="True")].type}')
      [[ "$estado" == *Complete* || "$estado" == *Failed* ]] || pendentes=1
    done
    kubectl top pod -n "$NS" -l app=poc-ffmpeg --no-headers 2> /dev/null | sed "s/^/top $(date -u +%T) /" || true
    ((pendentes)) || break
    sleep 5
  done
  for job in "$@"; do
    echo "-- $job: nó $(kubectl get pod -n "$NS" -l "job-name=$job" -o jsonpath='{.items[0].spec.nodeName}')"
    kubectl logs -n "$NS" "job/$job" -c medir || kubectl describe pod -n "$NS" -l "job-name=$job" | tail -n 15
  done
}

echo "PoC do ffmpeg no EKS, $(date -u +%FT%TZ), requests 500m/1Gi, limits 2/3Gi"
for v in 1min-720p 1min-1080p 5min-1080p 5min-4k; do
  criar_job "ffmpeg-$v" "$v"
  acompanhar "ffmpeg-$v"
done

echo "== 2 Jobs simultâneos de 5 min 1080p no mesmo nó"
no=$(kubectl get nodes -o jsonpath='{.items[0].metadata.labels.kubernetes\.io/hostname}')
criar_job ffmpeg-par-1 5min-1080p "$no"
criar_job ffmpeg-par-2 5min-1080p "$no"
acompanhar ffmpeg-par-1 ffmpeg-par-2
