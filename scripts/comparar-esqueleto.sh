#!/usr/bin/env bash
# Compara um servico ja gerado com o que o template geraria hoje. Serve para propagar correcoes:
# gera o servico num diretorio temporario (sem verify) e roda diff -ru so nas partes que vem do
# esqueleto. Os contratos ficam de fora (cada repositorio sincroniza a sua copia).
#
# Uso: scripts/comparar-esqueleto.sh <videos|processador|notificacao> [--destino DIR]
#   --destino  pasta onde esta fiapx-<svc> (padrao $WORKSPACE ou /home/rede/git/fase5)
# Saida 0: sem diferencas; 1: ha diferencas (o diff e impresso); 2: uso incorreto.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DESTINO_BASE="${WORKSPACE:-/home/rede/git/fase5}"
SVC=""
USO="Uso: $0 <videos|processador|notificacao> [--destino DIR]"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --destino) [[ $# -ge 2 ]] || { echo "$USO" >&2; exit 2; }; DESTINO_BASE="$2"; shift 2 ;;
    -*) echo "Opcao desconhecida: $1" >&2; exit 2 ;;
    *) SVC="$1"; shift ;;
  esac
done
case "$SVC" in
  videos) MODO=sql ;;
  processador) MODO=sem-banco ;;
  notificacao) MODO=dynamo ;;
  *) echo "$USO" >&2; exit 2 ;;
esac

REAL="$DESTINO_BASE/fiapx-$SVC"
[[ -d "$REAL" ]] || { echo "Servico nao encontrado em $REAL" >&2; exit 2; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
"$DIR/novo-servico.sh" "$SVC" "$MODO" --destino "$TMP" --sem-verify > /dev/null
GERADO="$TMP/fiapx-$SVC"

PACOTE="br/com/fiap/soat/fiapx/$SVC"
CAMINHOS=(
  "src/main/java/$PACOTE/config"
  "src/main/java/$PACOTE/application/mensageria"
  "src/main/java/$PACOTE/adapters/in/messaging"
  "src/main/java/$PACOTE/adapters/in/web/security"
  "src/main/java/$PACOTE/adapters/out/messaging"
  "src/main/java/$PACOTE/adapters/out/persistence/mensageria"
  "src/main/java/$PACOTE/domain/exception"
  "src/main/resources/db/migration/V1__mensageria.sql"
  "src/test/java/$PACOTE/support"
  "k8s"
  ".github"
  ".mvn"
  "mvnw"
  "Dockerfile"
  ".dockerignore"
  "scripts/sincronizar-contratos.sh"
)

diferente=false
for caminho in "${CAMINHOS[@]}"; do
  [[ -e "$GERADO/$caminho" || -e "$REAL/$caminho" ]] || continue
  # -N: arquivo que existe num lado so aparece inteiro no diff
  if ! diff -ruN "$GERADO/$caminho" "$REAL/$caminho" > "$TMP/diff.txt" 2>&1; then
    diferente=true
    sed "s#$GERADO#template#g; s#$REAL#$SVC#g" "$TMP/diff.txt"
  fi
done

if $diferente; then
  echo "== fiapx-$SVC diverge do template nos trechos acima" >&2
  exit 1
fi
echo "== fiapx-$SVC igual ao template nas partes comuns"
