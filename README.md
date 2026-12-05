# fiapx-infra

Infraestrutura compartilhada do FIAP X (Hackathon SOAT Fase 5): EKS, borda, mensageria, reusable workflows, template de serviço e ambiente local.

A documentação de arquitetura fica no [`fiapx-arquitetura`](https://github.com/fiap-postech-hacka-lf/fiapx-arquitetura). Nomes, portas e regras comuns aos repositórios estão em [`docs/convencoes.md`](docs/convencoes.md).

## Estrutura

| Pasta | Conteúdo |
|---|---|
| `.github/workflows/` | Reusable workflows e o `ci.yml` deste repositório |
| `docs/` | Convenções |
| `scripts/` | Administração da organização |

## Scripts

| Script | O que faz |
|---|---|
| `scripts/criar-repos.sh [--dry-run]` | Cria os 6 repositórios na org, aplica as configurações padrão e clona no workspace local |
| `scripts/aplicar-ruleset.sh <repo> [--dry-run] [--forcar]` | Aplica o ruleset `main-protegida` (`scripts/ruleset-main.json`) na `main`, depois de conferir os checks obrigatórios |
| `scripts/atualizar-credenciais.sh [--fixos] [--dry-run]` | Grava os secrets da org. Sem argumentos: os 3 da AWS. Com `--fixos`: SonarCloud (Actions e Dependabot) e Datadog |

Todos são idempotentes e precisam do `gh` autenticado com o escopo `admin:org`.

## Reusable workflows

| Workflow | Quem chama | Check gerado |
|---|---|---|
| `servico-ci.yml` | Os 3 serviços | `ci / build` |
| `frontend-ci.yml` | `fiapx-frontend` | `ci / build` |
| `terraform-ci.yml` | Este repositório (caminho local) | `ci / terraform` |
| `servico-cd.yml` | Serviços e frontend, depois do CI verde na `main` | — |

Os chamadores usam o job `ci` (ou `cd`), `secrets: inherit` e a tag móvel `@v1`. Uma mudança compatível é validada num repositório e só então a tag é movida (`git tag -f v1 && git push -f origin v1`, mais o `v1.x.y` imutável). Mudança incompatível vira `v2`.

O `servico-cd.yml` só faz deploy a partir de `workflow_dispatch` ou do CI de push no próprio repositório. Antes do deploy ele confere o ambiente:

| Situação | Resultado |
|---|---|
| A org não tem os secrets da AWS | Verde, com o aviso "credenciais AWS ausentes; CD pulado" |
| O SSM `/fiapx/cluster/nome` não existe | Verde, com o aviso "EKS desligado; CD pulado" |
| Credenciais incompletas ou expiradas | Falha, pedindo o `atualizar-credenciais.sh` |

## Rotina de cada sessão do AWS Academy

As credenciais do Learner Lab expiram em poucas horas. No início de **toda** sessão:

1. copie o bloco de "AWS Details → AWS CLI" para `~/.aws/credentials` (perfil `default`);
2. rode `scripts/atualizar-credenciais.sh`, que valida as credenciais, mostra o account ID e atualiza os secrets `AWS_*` da org.

Os secrets fixos (`SONAR_TOKEN`, `DATADOG_API_KEY`, `DATADOG_APP_KEY`) só são regravados quando mudam: `scripts/atualizar-credenciais.sh --fixos` pede cada valor sem eco (Enter vazio pula).

## Licença

[MIT](LICENSE).
