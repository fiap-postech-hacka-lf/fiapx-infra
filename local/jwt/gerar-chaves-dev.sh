#!/usr/bin/env bash
# Gera o par RSA de desenvolvimento (dev-private.pem e dev-public.pem, ignorados pelo git).
# Uso: ./gerar-chaves-dev.sh [--forcar]
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
case "${1:-}" in
  "") FORCAR=false ;;
  --forcar) FORCAR=true ;;
  *) echo "Uso: $0 [--forcar]" >&2; exit 1 ;;
esac

if [[ -f "$DIR/dev-private.pem" ]] && ! $FORCAR; then
  echo "Chaves ja existem em $DIR (use --forcar para gerar outras)."
  exit 0
fi

(umask 077 && openssl genpkey -quiet -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$DIR/dev-private.pem")
openssl pkey -in "$DIR/dev-private.pem" -pubout -out "$DIR/dev-public.pem"
echo "Chaves geradas em $DIR"
