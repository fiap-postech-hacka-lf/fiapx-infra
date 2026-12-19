# fiapx-infra

Infraestrutura compartilhada do FIAP X (Hackathon SOAT Fase 5): EKS, borda, mensageria, reusable workflows, template de serviço e ambiente local.

A documentação de arquitetura fica no [`fiapx-arquitetura`](https://github.com/fiap-postech-hacka-lf/fiapx-arquitetura). Nomes, portas e regras comuns aos repositórios estão em [`docs/convencoes.md`](docs/convencoes.md).

## Estrutura

| Pasta | Conteúdo |
|---|---|
| `.github/workflows/` | Reusable workflows e o `ci.yml` deste repositório |
| `docs/` | Convenções |
| `k8s/` | Namespace e echo de diagnóstico da borda |
| `local/` | Ambiente local: docker compose, LocalStack, tokens de desenvolvimento ([README](local/README.md)) |
| `poc/` | Provas de conceito (KEDA, Cognito, URL pré-assinada, ffmpeg, SMTP), com os resultados |
| `scripts/` | Ambiente na AWS, administração da organização e geração de serviços |
| `templates/servico-base/` | Esqueleto dos 3 serviços Java |
| `terraform/` | Stacks `cluster`, `mensageria`, `identidade` e `borda` |

## Scripts

| Script | O que faz |
|---|---|
| `scripts/criar-repos.sh [--dry-run]` | Cria os 6 repositórios na org, aplica as configurações padrão e clona no workspace local |
| `scripts/aplicar-ruleset.sh <repo> [--dry-run] [--forcar]` | Aplica o ruleset `main-protegida` (`scripts/ruleset-main.json`) na `main`, depois de conferir os checks obrigatórios |
| `scripts/atualizar-credenciais.sh [--fixos] [--dry-run]` | Grava os secrets da org. Sem argumentos: os 3 da AWS. Com `--fixos`: SonarCloud (Actions e Dependabot) e Datadog |
| `scripts/novo-servico.sh <svc> <sql\|dynamo\|sem-banco>` | Gera um serviço a partir do template e roda o `./mvnw verify` nele |
| `scripts/comparar-esqueleto.sh <svc>` | Mostra onde um serviço diverge do template |

Os três primeiros são idempotentes e precisam do `gh` autenticado com o escopo `admin:org`. O `novo-servico.sh` precisa do Docker e do `fiapx-arquitetura` clonado ao lado.

## Subir e destruir o ambiente

O ambiente só fica ligado durante o trabalho (cerca de US$ 0,30 por hora; ver a [RFC-H-01](https://github.com/fiap-postech-hacka-lf/fiapx-arquitetura/blob/main/docs/rfc/RFC-H-01-capacidade-e-custo.md)). Depois de renovar as credenciais:

| Passo | Comando | Duração |
|---|---|---|
| Subir tudo (cluster, mensageria, borda, serviços, smoke e usuários de teste) | `scripts/subir-ambiente.sh` | ~15 min sem os serviços |
| Conferir a borda | `scripts/smoke-borda.sh` | < 1 min |
| Destruir e conferir órfãos | `scripts/destruir-ambiente.sh` | ~12 min |

**Sempre destrua no fim da sessão**, mesmo que algo tenha falhado. A URL da API é fixa e responde 503 enquanto o cluster está desligado.

| Script de apoio | O que faz |
|---|---|
| `scripts/bootstrap-state.sh` | Cria o bucket de state (uma vez por conta) |
| `scripts/verificar-orfaos.sh` | Lista o que sobrou na conta (só leitura) |
| `scripts/destruir-stack.sh <stack>` | Destrói uma stack isolada |
| `scripts/seed-usuarios.sh [--quantidade N]` | Cria os usuários de teste no Cognito |
| `scripts/token-teste.sh [NN] [--id]` | Imprime o token de um usuário de teste |
| `scripts/gravar-segredo-smtp.sh` | Grava o secret do SMTP, lendo a senha sem eco |

## Template de serviço

`templates/servico-base/` é a fonte única do que os serviços têm em comum: segurança (access token do Cognito), erros em `application/problem+json`, logs e métricas, mensageria SNS/SQS, contratos, Dockerfile, manifestos e workflows. A persistência define a variante, e os blocos `[SQL]` e `[DYNAMO]` são removidos conforme ela:

| Variante | Serviço | Persistência e mensageria |
|---|---|---|
| `sql` | `fiapx-videos` | Postgres, Flyway, outbox e `mensagem_processada` |
| `dynamo` | `fiapx-notificacao` | SDK do DynamoDB |
| `sem-banco` | `fiapx-processador` | Publicação direta |

O check `template` roda o `./mvnw verify` no template completo. Mudança que mexa nas marcas das variantes também é validada gerando as três.

Os contratos em `templates/servico-base/src/test/resources/contratos/` são uma cópia do `fiapx-arquitetura` (commit em `VERSAO`), atualizada com `templates/servico-base/scripts/sincronizar-contratos.sh ../fiapx-arquitetura`.

## Reusable workflows

| Workflow | Quem chama | Check gerado |
|---|---|---|
| `servico-ci.yml` | Os 3 serviços | `ci / build` |
| `frontend-ci.yml` | `fiapx-frontend` | `ci / build` |
| `terraform-ci.yml` | Este repositório (caminho local) | `ci / terraform` |
| `servico-cd.yml` | Serviços e frontend, depois do CI verde na `main` | — |

O `servico-ci.yml` aceita o input opcional `pacotes-apt` (lista separada por espaço, padrão vazio), que instala pacotes do apt antes do Maven; o `fiapx-processador` passa `ffmpeg`.

Os chamadores usam o job `ci` (ou `cd`), `secrets: inherit` e a tag móvel `@v1`. Uma mudança compatível é validada num repositório e só então a tag é movida (`git tag -f v1 && git push -f origin v1`, mais o `v1.x.y` imutável). Mudança incompatível vira `v2`.

O `servico-cd.yml` só faz deploy a partir de `workflow_dispatch` ou do CI de push no próprio repositório. Antes do deploy ele confere o ambiente:

| Situação | Resultado |
|---|---|
| A org não tem os secrets da AWS | Verde, com o aviso "credenciais AWS ausentes; CD pulado" |
| O SSM `/fiapx/cluster/nome` não existe | Verde, com o aviso "EKS desligado; CD pulado" |
| Credenciais incompletas ou expiradas | Falha, pedindo o `atualizar-credenciais.sh` |

## Rotina de cada sessão do AWS Academy

As credenciais do Learner Lab expiram em 4 horas. No início de **toda** sessão (clique em *Start Lab* mesmo que ele já esteja ligado):

1. copie o bloco de "AWS Details → AWS CLI" para `~/.aws/credentials` (perfil `default`);
2. rode `scripts/atualizar-credenciais.sh`, que valida as credenciais, mostra o account ID e atualiza os secrets `AWS_*` da org.

Os secrets fixos (`SONAR_TOKEN`, `DATADOG_API_KEY`, `DATADOG_APP_KEY`) só são regravados quando mudam: `scripts/atualizar-credenciais.sh --fixos` pede cada valor sem eco (Enter vazio pula).

## Licença

[MIT](LICENSE).
