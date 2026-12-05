#!/usr/bin/env bash
# Cria os 6 repositórios do FIAP X na org, aplica as configurações padrão e
# clona cada um no workspace local. Idempotente: pode rodar de novo.
#
# Uso: scripts/criar-repos.sh [--dry-run]
# Variáveis: ORG (padrão fiap-postech-hacka-lf), WORKSPACE (padrão /home/rede/git/fase5)
set -euo pipefail

ORG="${ORG:-fiap-postech-hacka-lf}"
WORKSPACE="${WORKSPACE:-/home/rede/git/fase5}"
DRY_RUN=false
case "${1:-}" in
  "") ;;
  --dry-run) DRY_RUN=true ;;
  *) echo "Uso: $0 [--dry-run]" >&2; exit 1 ;;
esac

# Ordem fixa (array associativo não preserva ordem): "repo|descrição"
REPOS=(
  "fiapx-infra|FIAP X: EKS, borda, mensageria, reusable workflows, template de serviço e ambiente local"
  "fiapx-arquitetura|FIAP X: documentação de arquitetura (discovery, C4, ADRs e contratos)"
  "fiapx-videos|FIAP X: serviço Vídeos (upload, status, download e reprocessamento)"
  "fiapx-processador|FIAP X: worker que extrai os frames com ffmpeg e gera o zip"
  "fiapx-notificacao|FIAP X: e-mail de aviso quando o processamento falha"
  "fiapx-frontend|FIAP X: interface web (React + Mantine)"
)

run() {
  if $DRY_RUN; then
    printf '[dry-run]'; printf ' %q' "$@"; printf '\n'
  else
    "$@"
  fi
}

gh auth status >/dev/null 2>&1 || { echo "gh não autenticado: rode 'gh auth login'" >&2; exit 1; }
gh api "orgs/$ORG" --jq .login >/dev/null || { echo "Org $ORG não encontrada" >&2; exit 1; }
run mkdir -p "$WORKSPACE"

for item in "${REPOS[@]}"; do
  repo="${item%%|*}"
  descricao="${item#*|}"
  echo "== $ORG/$repo"

  if gh repo view "$ORG/$repo" >/dev/null 2>&1; then
    echo "   já existe"
  else
    run gh repo create "$ORG/$repo" --public --description "$descricao"
  fi

  # Só squash (título do PR vira o commit), auto-merge, apaga a branch após o merge,
  # sem wiki e projects, e secret scanning com push protection (grátis em repo público).
  run gh repo edit "$ORG/$repo" \
    --description "$descricao" \
    --enable-squash-merge --squash-merge-commit-message pr-title-description \
    --enable-merge-commit=false --enable-rebase-merge=false \
    --enable-auto-merge --delete-branch-on-merge \
    --enable-wiki=false --enable-projects=false \
    --enable-secret-scanning --enable-secret-scanning-push-protection

  destino="$WORKSPACE/$repo"
  url="https://github.com/$ORG/$repo.git"
  if [[ -d "$destino/.git" ]]; then
    # Repositório iniciado localmente: só liga o remoto, sem clonar por cima.
    if origem=$(git -C "$destino" remote get-url origin 2>/dev/null); then
      echo "   já ligado a $origem em $destino"
    else
      run git -C "$destino" remote add origin "$url"
    fi
  else
    run git clone "$url" "$destino"
    # Clone de repositório vazio herda init.defaultBranch (master se não configurado).
    if ! $DRY_RUN && ! git -C "$destino" rev-parse --verify -q HEAD >/dev/null; then
      git -C "$destino" symbolic-ref HEAD refs/heads/main
    fi
  fi
done

if ! $DRY_RUN; then
  echo
  echo "Repositórios na org:"
  gh repo list "$ORG" --limit 20 --json name,visibility --jq '.[] | "  \(.name) (\(.visibility))"'
fi
