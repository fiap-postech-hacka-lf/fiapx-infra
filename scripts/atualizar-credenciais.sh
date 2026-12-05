#!/usr/bin/env bash
# Grava os secrets da org usados pelos workflows. Idempotente: sobrescreve o valor atual.
#
# Uso:
#   scripts/atualizar-credenciais.sh [--dry-run]           # 3 secrets da AWS a partir do perfil local
#   scripts/atualizar-credenciais.sh --fixos [--dry-run]   # SonarCloud e Datadog (API e Application Key)
# Variáveis: ORG (padrão fiap-postech-hacka-lf), AWS_PROFILE (padrão default)
#
# Rodar sem argumentos no início de TODA sessão do AWS Academy (as credenciais expiram).
# Nenhum valor é impresso: o valor vai para o gh pela entrada padrão, nunca por argumento
# (argumentos aparecem no `ps` e no histórico).
set -euo pipefail

ORG="${ORG:-fiap-postech-hacka-lf}"
PERFIL="${AWS_PROFILE:-default}"
DRY_RUN=false
FIXOS=false

for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=true ;;
    --fixos) FIXOS=true ;;
    -h|--help) sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Argumento desconhecido: $arg" >&2; exit 1 ;;
  esac
done

# Grava um secret da org. $3 é o app (actions ou dependabot). Com o 4º argumento
# (repositório), a visibilidade é selected: só esse repositório enxerga o secret.
# Sem ele, é all (no plano Free só chega a repositórios públicos).
gravar() {
  local nome="$1" valor="$2" app="$3" repo="${4:-}"
  local escopo=(--visibility all)
  [[ -z "$repo" ]] || escopo=(--visibility selected --repos "$repo")
  if $DRY_RUN; then
    echo "   [dry-run] gh secret set $nome --org $ORG --app $app ${escopo[*]} (${#valor} caracteres)"
  else
    printf '%s' "$valor" | gh secret set "$nome" --org "$ORG" --app "$app" "${escopo[@]}"
    echo "   $nome gravado ($app)"
  fi
}

# Remove espaços e quebras de linha nas pontas (comum ao colar no terminal).
aparar() {
  local v="$1"
  v="${v#"${v%%[![:space:]]*}"}"
  v="${v%"${v##*[![:space:]]}"}"
  printf '%s' "$v"
}

listar() {
  gh secret list --org "$ORG" --app "$1" --json name,updatedAt,visibility \
    --jq '.[] | "  \(.name) (\(.visibility), atualizado em \(.updatedAt))"'
}

gh auth status >/dev/null 2>&1 || { echo "gh não autenticado: rode 'gh auth login'" >&2; exit 1; }
# Listar secrets da org exige o escopo admin:org: falha aqui em vez de no meio da gravação.
gh api "orgs/$ORG/actions/secrets" --silent 2>/dev/null \
  || { echo "Sem acesso aos secrets da org $ORG: rode 'gh auth refresh -s admin:org'" >&2; exit 1; }

if $FIXOS; then
  echo "== Secrets fixos da org $ORG (Enter vazio pula o secret)"
  for nome in SONAR_TOKEN DATADOG_API_KEY DATADOG_APP_KEY; do
    valor=""
    read -rs -p "$nome: " valor || true
    echo >&2
    valor="$(aparar "$valor")"
    if [[ -z "$valor" ]]; then
      echo "   $nome pulado"
      continue
    fi
    case "$nome" in
      SONAR_TOKEN)
        # Os PRs do Dependabot não leem os secrets do Actions: o mesmo valor vai nos dois.
        gravar "$nome" "$valor" actions
        gravar "$nome" "$valor" dependabot
        ;;
      # A Application Key escreve dashboards e monitores: só o fiapx-infra a enxerga.
      DATADOG_APP_KEY) gravar "$nome" "$valor" actions fiapx-infra ;;
      *) gravar "$nome" "$valor" actions ;;
    esac
  done
  unset valor
else
  echo "== Credenciais AWS do perfil '$PERFIL'"
  command -v aws >/dev/null || { echo "AWS CLI não encontrada" >&2; exit 1; }
  access_key="$(aws configure get aws_access_key_id --profile "$PERFIL" || true)"
  secret_key="$(aws configure get aws_secret_access_key --profile "$PERFIL" || true)"
  session_token="$(aws configure get aws_session_token --profile "$PERFIL" || true)"
  if [[ -z "$access_key" || -z "$secret_key" || -z "$session_token" ]]; then
    echo "Perfil '$PERFIL' incompleto: cole o bloco de 'AWS Details -> AWS CLI' do Academy em ~/.aws/credentials" >&2
    exit 1
  fi

  conta="$(aws sts get-caller-identity --profile "$PERFIL" --query Account --output text 2>/dev/null)" \
    || { echo "Credenciais inválidas ou expiradas: reinicie o Learner Lab e copie o bloco de novo" >&2; exit 1; }
  echo "   conta AWS: $conta"

  gravar AWS_ACCESS_KEY_ID "$access_key" actions
  gravar AWS_SECRET_ACCESS_KEY "$secret_key" actions
  gravar AWS_SESSION_TOKEN "$session_token" actions
  unset access_key secret_key session_token
fi

echo
echo "Secrets da org $ORG (Actions):"
listar actions
echo "Secrets da org $ORG (Dependabot):"
listar dependabot
