#!/usr/bin/env bash
# Destrói o ambiente efêmero: dispara o workflow destruir-ambiente.yml do fiapx-infra (que roda
# os terraform destroy na ordem inversa da subida, no GitHub, porque leva ~20 min), espera o
# fim e confere os órfãos localmente com verificar-orfaos.sh. Não toca em identidade nem borda.
#
# Uso: scripts/destruir-ambiente.sh [--dry-run]
#   --dry-run: só mostra o disparo; a verificação de órfãos (só leitura) roda assim mesmo
# Variáveis: ORG (padrão fiap-postech-hacka-lf)
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ORG="${ORG:-fiap-postech-hacka-lf}"
DRY_RUN=false

for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=true ;;
    -h|--help) sed -n '2,/^set -euo/p' "$0" | grep '^#' | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Argumento desconhecido: $arg" >&2; exit 1 ;;
  esac
done

# shellcheck source=scripts/lib-workflows.sh
source "$DIR/lib-workflows.sh"

gh auth status > /dev/null 2>&1 || { echo "gh não autenticado: rode 'gh auth login'" >&2; exit 1; }
inicio=$SECONDS

echo "== 0) Credenciais do Academy nos secrets da org"
if $DRY_RUN; then
  "$DIR/atualizar-credenciais.sh" --dry-run
else
  "$DIR/atualizar-credenciais.sh"
fi

echo
echo "== 1) fiapx-infra / destruir-ambiente.yml"
disparar_e_esperar fiapx-infra destruir-ambiente.yml -f confirmacao=destruir
echo "   duração: $(formatar_duracao $((SECONDS - inicio)))"

echo
echo "== 2) Órfãos"
"$DIR/verificar-orfaos.sh"
