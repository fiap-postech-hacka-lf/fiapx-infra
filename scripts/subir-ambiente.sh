#!/usr/bin/env bash
# Sobe o ambiente efêmero do zero, nesta ordem:
#   0) atualizar-credenciais.sh   1) cluster.yml (cluster + KEDA + mensageria)
#   2) persistente.yml stack=borda (reaplica a borda: o NLB é novo, só muda o destino)
#   3) CDs de videos, processador, notificacao e frontend (só quem tem infra/*.tf na main)
#   4) smoke-borda.sh   5) seed-usuarios.sh (idempotente)   6) resumo
# Cada workflow é disparado com o gh já autenticado e acompanhado até o fim (sem PAT).
# No fim imprime a URL da API e o tempo de cada etapa (dado da RFC-H-01).
#
# Uso: scripts/subir-ambiente.sh [--dry-run]
#   --dry-run: mostra a ordem e o que seria disparado, sem disparar nada
# Variáveis: ORG (padrão fiap-postech-hacka-lf), AWS_REGION (padrão us-east-1)
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ORG="${ORG:-fiap-postech-hacka-lf}"
# O perfil local pode não ter região: sem isto, o resumo final sai sem a URL da API (NoRegion).
export AWS_DEFAULT_REGION="${AWS_REGION:-us-east-1}"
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

# Ordem: o videos primeiro (dono do RDS e do bucket), depois processador e notificacao
# (consumidores) e o frontend por último.
SERVICOS=(videos processador notificacao frontend)
TEMPOS=()

# cronometrar <etapa> <comando...>: roda o comando e guarda a duração no resumo.
cronometrar() {
  local etapa="$1" inicio=$SECONDS rc=0
  shift
  "$@" || rc=$?
  TEMPOS+=("$(printf '%-28s %s' "$etapa" "$(formatar_duracao $((SECONDS - inicio)))")")
  return "$rc"
}

# tem_infra <repo>: a main tem pelo menos um infra/*.tf.
tem_infra() {
  local n
  n=$(gh api "repos/$ORG/$1/contents/infra?ref=main" \
    --jq '[.[] | select(.type == "file" and (.name | endswith(".tf")))] | length' 2> /dev/null) || n=0
  [[ "$n" -gt 0 ]]
}

gh auth status > /dev/null 2>&1 || { echo "gh não autenticado: rode 'gh auth login'" >&2; exit 1; }
inicio_total=$SECONDS

echo "== 0) Credenciais do Academy nos secrets da org"
if $DRY_RUN; then
  "$DIR/atualizar-credenciais.sh" --dry-run
else
  "$DIR/atualizar-credenciais.sh"
fi

echo
echo "== 1) Cluster e mensageria: fiapx-infra / cluster.yml"
cronometrar "cluster.yml" disparar_e_esperar fiapx-infra cluster.yml
# Aponta o kubectl local para o cluster novo (o contexto antigo pode ser de outra conta).
if ! $DRY_RUN; then
  aws eks update-kubeconfig --name "$(aws ssm get-parameter --name /fiapx/cluster/nome --query Parameter.Value --output text)" --alias fiapx > /dev/null
  echo "   kubectl: contexto fiapx"
fi

echo
echo "== 2) Borda: fiapx-infra / persistente.yml stack=borda"
cronometrar "persistente.yml (borda)" disparar_e_esperar fiapx-infra persistente.yml -f stack=borda

echo
echo "== 3) Serviços (ordem: ${SERVICOS[*]})"
for svc in "${SERVICOS[@]}"; do
  repo="fiapx-$svc"
  if tem_infra "$repo"; then
    echo " - $repo: cd.yml"
    cronometrar "cd.yml ($svc)" disparar_e_esperar "$repo" cd.yml
  else
    echo " - $repo: sem infra/*.tf na main, pulado"
  fi
done

echo
echo "== 4) Smoke da borda"
smoke_ok=true
if $DRY_RUN; then
  echo "   [dry-run] scripts/smoke-borda.sh"
else
  cronometrar "smoke-borda.sh" "$DIR/smoke-borda.sh" || smoke_ok=false
fi

echo
echo "== 5) Usuários de teste"
if $DRY_RUN; then
  "$DIR/seed-usuarios.sh" --dry-run
else
  "$DIR/seed-usuarios.sh"
fi

echo
echo "== 6) Resumo"
if ! $DRY_RUN; then
  echo "API: $(aws ssm get-parameter --name /fiapx/borda/api-url --query Parameter.Value --output text)"
fi
for linha in "${TEMPOS[@]}"; do
  echo "   $linha"
done
echo "   $(printf '%-28s %s' "total" "$(formatar_duracao $((SECONDS - inicio_total)))")"

if ! $smoke_ok; then
  echo "Smoke da borda com falhas (ver acima)." >&2
  exit 1
fi
