#!/usr/bin/env bash
# Roda o gerar_url.py num contêiner com boto3 e a credencial do Lab (~/.aws, só leitura).
# Uso: poc/presign/gerar-url.sh put|post|get --chave videos/x [--bytes N] [--if-none-match]
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGEM=fiapx-poc-boto3:local

docker image inspect "$IMAGEM" > /dev/null 2>&1 \
  || printf 'FROM python:3.12-slim\nRUN pip install --no-cache-dir -q boto3\n' | docker build -q -t "$IMAGEM" - >&2

conta=$(aws sts get-caller-identity --query Account --output text)
exec docker run --rm -u "$(id -u):$(id -g)" -e HOME=/h \
  -v "$HOME/.aws:/h/.aws:ro" -v "$DIR/gerar_url.py:/gerar_url.py:ro" \
  "$IMAGEM" python /gerar_url.py "$@" --bucket "fiapx-poc-$conta"
