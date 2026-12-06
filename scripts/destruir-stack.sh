#!/usr/bin/env bash
# Destrói uma stack Terraform guardada no backend S3 da conta (bucket fiapx-tfstate-<conta>).
# Idempotente: state vazio (já destruído ou nunca aplicado) é pulado sem erro.
# Chamado pelo workflow destruir-ambiente.yml; serve também para destruir uma stack à mão.
#
# Uso:
#   scripts/destruir-stack.sh [--dry-run] <diretório-terraform> <key-do-state>
#   scripts/destruir-stack.sh [--dry-run] <cluster|mensageria>
#   scripts/destruir-stack.sh --persistente <identidade|borda>   # pede para digitar o nome da stack
#   --dry-run: só mostra o plano de destroy (sem lock no state)
# As persistentes têm prevent_destroy: destruí-las exige remover a proteção num PR antes
# (só no fim do projeto, T10.09, ou se a conta mudar).
# Variáveis: AWS_REGION (padrão us-east-1)
set -euo pipefail

REGIAO="${AWS_REGION:-us-east-1}"
RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DRY_RUN=false
PERSISTENTE=false
posicionais=()

for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=true ;;
    --persistente) PERSISTENTE=true ;;
    -h|--help) sed -n '2,/^set -euo/p' "$0" | grep '^#' | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "Argumento desconhecido: $arg" >&2; exit 1 ;;
    *) posicionais+=("$arg") ;;
  esac
done

# Modo curto: o nome da stack resolve o diretório e a key (3.1 das convenções).
if [[ ${#posicionais[@]} -eq 1 ]]; then
  stack="${posicionais[0]}"
  case "$stack" in
    cluster|mensageria)
      $PERSISTENTE && { echo "A stack '$stack' é efêmera: tire o --persistente." >&2; exit 1; } ;;
    identidade|borda)
      $PERSISTENTE || { echo "A stack '$stack' é persistente: use --persistente." >&2; exit 1; } ;;
    *) echo "Stack desconhecida: $stack (cluster, mensageria, identidade ou borda)" >&2; exit 1 ;;
  esac
  posicionais=("$RAIZ/terraform/$stack" "fiapx-infra/$stack/terraform.tfstate")
  if $PERSISTENTE && ! $DRY_RUN; then
    read -r -p "Digite o nome da stack ($stack) para confirmar a destruição: " digitado
    [[ "$digitado" == "$stack" ]] || { echo "Confirmação não confere: nada foi feito." >&2; exit 1; }
  fi
fi

[[ ${#posicionais[@]} -eq 2 ]] || {
  echo "Uso: $0 [--dry-run] <diretório-terraform> <key-do-state> | <stack> | --persistente <stack>" >&2
  exit 1
}
dir="${posicionais[0]}"
key="${posicionais[1]}"
[[ -d "$dir" ]] || { echo "Diretório não existe: $dir" >&2; exit 1; }

conta=$(aws sts get-caller-identity --query Account --output text)
terraform -chdir="$dir" init -input=false -reconfigure \
  -backend-config="bucket=fiapx-tfstate-${conta}" \
  -backend-config="key=${key}" \
  -backend-config="region=${REGIAO}" \
  -backend-config="use_lockfile=true"

# Sem state, o "state list" sai com erro. Só esse caso conta como vazio: qualquer outro
# erro (credencial, permissão) precisa falhar, e não pular o destroy em silêncio.
erro=$(mktemp)
trap 'rm -f "$erro"' EXIT
if ! recursos=$(terraform -chdir="$dir" state list 2> "$erro"); then
  if grep -q 'No state file was found' "$erro"; then
    recursos=""
  else
    cat "$erro" >&2
    exit 1
  fi
fi
if [[ -z "$recursos" ]]; then
  echo "State vazio em $key: nada a destruir."
  exit 0
fi

if $DRY_RUN; then
  terraform -chdir="$dir" plan -destroy -input=false -lock=false
else
  terraform -chdir="$dir" destroy -input=false -auto-approve
fi
