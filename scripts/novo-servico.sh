#!/usr/bin/env bash
# Gera um servico a partir de templates/servico-base/.
#
# Copia, troca de tokens e remocoes da variante acontecem num diretorio temporario; so o
# resultado final e copiado para o destino, preservando o .git dele. O template nunca e alterado.
# Sem --forcar, para se o destino ja tiver qualquer arquivo alem do .git.
#
# Uso: scripts/novo-servico.sh <svc> <sql|dynamo|sem-banco> [--destino DIR] [--forcar] [--sem-verify]
#      novo-servico.sh videos sql
#      novo-servico.sh processador sem-banco
#      novo-servico.sh notificacao dynamo
#   --destino     pasta onde fica fiapx-<svc> (padrao $WORKSPACE ou /home/rede/git/fase5)
#   --forcar      regrava os arquivos do template num destino que ja tem conteudo; arquivos que nao
#                 vem do template (codigo de dominio) sao mantidos. Revise com git diff depois.
#   --sem-verify  nao roda o ./mvnw verify no fim (precisa de Docker para os Testcontainers)
#
# Os contratos saem de $FIAPX_ARQUITETURA (padrao: ../fiapx-arquitetura, ao lado do fiapx-infra).
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RAIZ="$(cd "$DIR/.." && pwd)"
TEMPLATE="$RAIZ/templates/servico-base"
ARQUITETURA="${FIAPX_ARQUITETURA:-$RAIZ/../fiapx-arquitetura}"
DESTINO_BASE="${WORKSPACE:-/home/rede/git/fase5}"
FORCAR=false
VERIFY=true
args=()

USO="Uso: $0 <videos|processador|notificacao> <sql|dynamo|sem-banco> [--destino DIR] [--forcar] [--sem-verify]"
uso() { echo "$USO" >&2; exit 1; }
falhar() { echo "ERRO: $*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --destino) [[ $# -ge 2 ]] || uso; DESTINO_BASE="$2"; shift 2 ;;
    --forcar) FORCAR=true; shift ;;
    --sem-verify) VERIFY=false; shift ;;
    -*) echo "Opcao desconhecida: $1" >&2; uso ;;
    *) args+=("$1"); shift ;;
  esac
done
[[ ${#args[@]} -eq 2 ]] || uso
SVC="${args[0]}"
MODO="${args[1]}"

# Variante, porta local e rota externa de cada servico (docs/convencoes.md).
ROTA=""
HPA=true
case "$SVC" in
  videos) CLASSE=Videos; PORTA=8081; ESPERADO=sql; ROTA="PathPrefix(\`/api/videos\`)" ;;
  processador) CLASSE=Processador; PORTA=8082; ESPERADO=sem-banco; HPA=false ;;
  notificacao) CLASSE=Notificacao; PORTA=8083; ESPERADO=dynamo ;;
  *) falhar "servico desconhecido: $SVC (videos, processador ou notificacao)" ;;
esac
[[ "$MODO" == sql || "$MODO" == dynamo || "$MODO" == sem-banco ]] || uso
[[ "$MODO" == "$ESPERADO" ]] || falhar "$SVC usa a variante $ESPERADO, nao $MODO"

[[ -d "$TEMPLATE" ]] || falhar "template nao encontrado em $TEMPLATE"
mkdir -p "$DESTINO_BASE"
ALVO="$(cd "$DESTINO_BASE" && pwd)/fiapx-$SVC"
case "$ALVO/" in "$RAIZ"/*) falhar "o destino nao pode ficar dentro do fiapx-infra ($RAIZ)" ;; esac

if [[ -d "$ALVO" ]] && [[ -n "$(find "$ALVO" -mindepth 1 -maxdepth 1 ! -name .git -print -quit)" ]]; then
  $FORCAR || falhar "$ALVO ja tem conteudo alem do .git; use --forcar para regravar os arquivos do template"
  echo "AVISO: --forcar: os arquivos do template serao regravados em $ALVO"
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
STAGE="$TMP/fiapx-$SVC"
mkdir "$STAGE"

echo "== fiapx-$SVC ($MODO) a partir de $TEMPLATE"

# 1) Copia os arquivos do template conhecidos pelo git (sem target/ e outros ignorados).
(
  cd "$TEMPLATE"
  git ls-files -co --exclude-standard -z | while IFS= read -r -d '' f; do
    if [[ -e "$f" ]]; then printf '%s\0' "$f"; fi
  done | tar --null -cf - -T -
) | tar -xf - -C "$STAGE"

# Arquivos de texto do staging que contem o padrao (lista vazia nao e erro).
arquivos_com() { grep -rlIE "$1" "$STAGE" || true; }

remover_blocos() {
  local marca="$1" f
  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    sed -i -E "/(<!--|#|\/\/) *\[$marca\]/,/(<!--|#|\/\/) *\[\/$marca\]/d" "$f"
  done <<< "$(arquivos_com "(<!--|#|//) *\[$marca\]")"
}

# 2) Variante: remove os blocos das outras variantes e depois as linhas de marcador que sobraram.
if [[ "$MODO" != sql ]]; then
  find "$STAGE/src" -type d -path '*/persistence/mensageria' -prune -exec rm -rf {} +
  rm -rf "$STAGE/src/main/resources/db"
  find "$STAGE/src" -mindepth 1 -type d -empty -delete
  remover_blocos SQL
  # Sem ProcessadorMensagem ate a fase do servico
  sed -i 's/^app\.messaging\.consumidor\.enabled=.*/app.messaging.consumidor.enabled=false/' \
    "$STAGE/src/main/resources/application.properties"
fi
if [[ "$MODO" != dynamo ]]; then
  remover_blocos DYNAMO
fi
while IFS= read -r f; do
  [[ -n "$f" ]] || continue
  sed -i -E '/^[[:space:]]*(<!--|#|\/\/) *\[\/?(SQL|DYNAMO)\]( *-->)?[[:space:]]*$/d' "$f"
done <<< "$(arquivos_com '\[/?(SQL|DYNAMO)\]')"

# 3) Tokens e pacote Java.
while IFS= read -r f; do
  [[ -n "$f" ]] || continue
  sed -i "s/ServicoBase/$CLASSE/g; s/servicobase/$SVC/g" "$f"
done <<< "$(arquivos_com 'servicobase|ServicoBase')"
for raiz_java in src/main/java src/test/java; do
  mv "$STAGE/$raiz_java/br/com/fiap/soat/fiapx/servicobase" "$STAGE/$raiz_java/br/com/fiap/soat/fiapx/$SVC"
done
mv "$STAGE/src/main/java/br/com/fiap/soat/fiapx/$SVC/ServicoBaseApplication.java" \
  "$STAGE/src/main/java/br/com/fiap/soat/fiapx/$SVC/${CLASSE}Application.java"

# 4) Porta local.
LOCAL="$STAGE/src/main/resources/application-local.properties"
grep -q '^server\.port=8080$' "$LOCAL" || falhar "server.port=8080 nao encontrado em application-local.properties"
sed -i "s/^server\.port=8080$/server.port=$PORTA/" "$LOCAL"
sed -i "s#localhost:8080#localhost:$PORTA#g" "$STAGE/README.md"

# 5) Rota externa e HPA.
INGRESS="$STAGE/k8s/ingressroute.yaml"
if [[ -n "$ROTA" ]]; then
  sed -i '/Trocado pelo novo-servico.sh/d' "$INGRESS"
  sed -i "s#__ROTAS_MATCH__#$ROTA#" "$INGRESS"
else
  rm "$INGRESS"
fi
$HPA || rm "$STAGE/k8s/hpa.yaml"

# 6) LICENSE, CLAUDE.md (so local: o gitignore global o ignora) e contratos.
cp "$RAIZ/LICENSE" "$STAGE/LICENSE"
mv "$STAGE/CLAUDE.md.tmpl" "$STAGE/CLAUDE.md"
"$STAGE/scripts/sincronizar-contratos.sh" "$ARQUITETURA"

# 7) Conferencias antes de copiar para o destino.
sobras="$(grep -rnIE 'servicobase|ServicoBase|__ROTAS_MATCH__|\[/?(SQL|DYNAMO)\]' "$STAGE" || true)"
[[ -z "$sobras" ]] || falhar "sobraram tokens ou marcadores:"$'\n'"$sobras"
if [[ "$MODO" != sql ]]; then
  sobras="$(grep -rnE 'jakarta\.persistence|springframework\.data|flyway|postgresql|datasource' \
    --include='*.java' --include='*.xml' --include='*.properties' "$STAGE" || true)"
  [[ -z "$sobras" ]] || falhar "sobrou referencia a SQL na variante $MODO:"$'\n'"$sobras"
fi
if [[ "$MODO" != dynamo ]]; then
  sobras="$(grep -rniE 'dynamodb' --include='*.java' --include='*.xml' --include='*.properties' "$STAGE/src" "$STAGE/pom.xml" || true)"
  [[ -z "$sobras" ]] || falhar "sobrou referencia ao DynamoDB na variante $MODO:"$'\n'"$sobras"
fi

# 8) Copia para o destino (o .git do destino nao e tocado).
mkdir -p "$ALVO"
cp -a "$STAGE/." "$ALVO/"
echo "   gerado em $ALVO"

if ! $VERIFY; then
  echo "   verify pulado (--sem-verify)"
  exit 0
fi

mkdir -p "$ALVO/target"
LOG="$ALVO/target/novo-servico-verify.log"
echo "   ./mvnw verify (log em $LOG)..."
if (cd "$ALVO" && ./mvnw -B verify > "$LOG" 2>&1); then
  echo "   OK: $(grep -E 'Tests run: [0-9]+, Failures' "$LOG" | tail -1 | sed 's/^\[INFO\] //')"
else
  tail -40 "$LOG" >&2
  falhar "./mvnw verify falhou em $ALVO (log completo em $LOG)"
fi
