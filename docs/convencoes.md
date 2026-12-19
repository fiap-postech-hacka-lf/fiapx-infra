# Convenções do FIAP X

Valem para todos os repositórios da organização [`fiap-postech-hacka-lf`](https://github.com/fiap-postech-hacka-lf). Os nomes de domínio (eventos, status, códigos de erro, chaves do S3) são definidos nos [contratos](https://github.com/fiap-postech-hacka-lf/fiapx-arquitetura/tree/main/docs/contratos) e nas [ADRs](https://github.com/fiap-postech-hacka-lf/fiapx-arquitetura/tree/main/docs/adr) do `fiapx-arquitetura` e não se repetem aqui.

## Repositórios

| Repositório | Tipo | Variante do template | Checks obrigatórios (ruleset) | SonarCloud |
|---|---|---|---|---|
| `fiapx-arquitetura` | Documentação e contratos | — | `ci / contratos` | não |
| `fiapx-infra` | Terraform, workflows, template, scripts e ambiente local | — | `ci / terraform` e `template` | não |
| `fiapx-videos` | Serviço Spring | `sql` | `ci / build` e `SonarCloud Code Analysis` | sim |
| `fiapx-processador` | Worker Spring | `sem-banco` | `ci / build` e `SonarCloud Code Analysis` | sim |
| `fiapx-notificacao` | Serviço Spring | `dynamo` | `ci / build` e `SonarCloud Code Analysis` | sim |
| `fiapx-frontend` | React + Vite | — | `ci / build` e `SonarCloud Code Analysis` | sim |

## Código Java

| Item | Convenção |
|---|---|
| `groupId` / `artifactId` | `br.com.fiap.soat` / `fiapx-<svc>` |
| Pacote base | `br.com.fiap.soat.fiapx.<svc>` (`videos`, `processador`, `notificacao`) |
| Classe principal | `VideosApplication`, `ProcessadorApplication`, `NotificacaoApplication` |
| Camadas | `domain/`, `application/`, `adapters/in\|out/`, `config/`. `domain` e `application` não importam `adapters`, Spring Web nem AWS SDK |
| Plataforma | Spring Boot 3.5.x; Java 21 com `spring.threads.virtual.enabled=true` |
| Versões fixadas | AWS SDK pelo BOM, sonar-maven-plugin 5.8+, JaCoCo 0.8.12+, `json-schema-validator` 3.x (só teste), LocalStack 4.14.0 (Testcontainers e compose), Postgres 17-alpine |
| Testes | o surefire roda `*Test` e `*IT` (sem failsafe), para o JaCoCo e o Sonar contarem os testes de integração; um único contexto Spring para todos os ITs (anotações só no `IntegracaoTest`) |
| Cobertura | JaCoCo ≥ 80% de linhas no `verify`; exclui só `*Application`. Nenhum pacote é excluído para fechar a meta |

## Portas locais

| Componente | Porta no host |
|---|---|
| `fiapx-videos` (perfil `local`) | 8081 |
| `fiapx-processador` (só actuator) | 8082 |
| `fiapx-notificacao` (só actuator) | 8083 |
| Postgres do Vídeos (banco `videos`) | 5433 |
| LocalStack | 4566 |
| Mailpit | SMTP 1025, interface web 8025 |
| Frontend (Vite) | 5173 |

No contêiner (EKS) todos usam a porta 8080.

## Kubernetes

| Item | Convenção |
|---|---|
| Namespace | `fiapx` |
| Deployment, Service e label | `fiapx-<svc>`, `fiapx-<svc>` (ClusterIP 8080) e `app: fiapx-<svc>` (o CD procura os pods por esse label) |
| ConfigMap e Secret | `fiapx-<svc>-config` e `fiapx-<svc>-secret`, gerados pelo CD a partir dos outputs do `infra/` |
| Rotas externas | Só o Vídeos (`PathPrefix(/api/videos)`) e o frontend (`/`) têm `IngressRoute` |
| Escala | HPA por CPU no Vídeos (2 a 3 réplicas); a Notificação fica com 1 réplica (RFC-H-01); o Processador escala por `ScaledObject` do KEDA e não tem HPA (os dois juntos brigariam pelas réplicas) |
| Tags do Datadog | `service=fiapx-<svc>`, `env=prd`, `version=<sha curto>` |

## Terraform

- Backend S3 `fiapx-tfstate-<accountId>` em `us-east-1`, `use_lockfile = true`, key `<nome-do-repo>/terraform.tfstate` (no `fiapx-infra`, uma por stack: `fiapx-infra/<stack>/terraform.tfstate`). Os workflows calculam o nome do bucket pela conta (`aws sts get-caller-identity`).
- `backend.tf` só com `backend "s3" {}`; provider AWS `~> 6.0`; `required_version = ">= 1.10.0, < 2.0.0"`; Terraform 1.15.8 no CI.
- Contrato entre o `infra/` de cada serviço e o CD: `infra/outputs.tf` expõe `ecr_repository_url`, `app_config` (vira o ConfigMap) e `app_secrets` (`sensitive`, vira o Secret).
- Parâmetros SSM em `/fiapx/<origem>/<nome>` (ADR-H-14). O CD só faz deploy se `/fiapx/cluster/nome` existir.
- **Bucket S3 no Academy:** não usar `aws_s3_bucket` (uma SCP nega `s3:GetBucketObjectLockConfiguration`). Criar com `aws_cloudformation_stack`, manter CORS, criptografia, política e notificação como recursos normais e esvaziar o bucket antes do destroy. Modelo em `poc/presign/terraform/main.tf`.
- **Esvaziar bucket no destroy:** o `infra/` do serviço pode expor o output opcional `buckets_para_esvaziar` (lista de nomes). O `destruir-stack.sh` lê o output antes do `destroy` e roda `aws s3 rm --recursive` em cada bucket que existir (só para buckets sem versionamento). O `verificar-orfaos.sh` também lista as stacks do CloudFormation `fiapx-*` fora de `DELETE_COMPLETE` e os parâmetros `/fiapx/videos/`.

## Stacks do `fiapx-infra`

| Stack | Ciclo de vida | Quem aplica | Conteúdo |
|---|---|---|---|
| `terraform/cluster` | efêmera | `cluster.yml` | EKS, node group, metrics-server, NLB, Traefik, KEDA |
| `terraform/mensageria` | efêmera | `cluster.yml`, depois do cluster | 2 tópicos SNS |
| `terraform/identidade` | **persistente** | `persistente.yml stack=identidade` | User pool e 2 app clients |
| `terraform/borda` | **persistente** | `persistente.yml stack=borda`, em cada subida | HTTP API, JWT authorizer, rotas e throttling |
| `poc/presign/terraform` | temporária | local | Bucket e fila da PoC |

## Parâmetros SSM

Nenhum segredo vai para o SSM.

| Parâmetro | Dono | Quem consome |
|---|---|---|
| `/fiapx/cluster/nome` | cluster | CD e scripts. É o sinal de "ambiente ligado" |
| `/fiapx/cluster/nlb-dns` | cluster | borda |
| `/fiapx/cluster/vpc-id`, `subnet-ids`, `node-security-group-id` | cluster | `infra/` dos serviços (RDS) |
| `/fiapx/mensageria/video-eventos-arn`, `processamento-eventos-arn` | mensageria | `infra/` dos consumidores e `app_config` dos produtores |
| `/fiapx/identidade/user-pool-id`, `issuer`, `client-id-frontend`, `client-id-testes` | identidade | borda, serviços (`COGNITO_ISSUER`, `COGNITO_CLIENT_IDS`), frontend e scripts |
| `/fiapx/borda/api-url`, `api-id` | borda | CORS do bucket, smoke e Postman |

## Nomes na AWS

| Recurso | Nome |
|---|---|
| Cluster e node group | `fiapx`, `fiapx-nodes` |
| NLB e target group | `fiapx-nlb`, `fiapx-traefik` |
| Diagnóstico da borda | `fiapx-echo`, em `/api/echo` |
| User pool e clients | `fiapx-usuarios`; `fiapx-frontend` e `fiapx-testes` |
| HTTP API, authorizer e log group | `fiapx-api`, `fiapx-cognito`, `/aws/apigateway/fiapx-api` |
| Secrets persistentes | `fiapx-notificacao-smtp`, `fiapx-usuarios-teste` |

## Persistência e destruição

- **Persistentes (lista fechada):** bucket de state, stacks `identidade` e `borda`, os 2 secrets, os parâmetros `/fiapx/identidade/*` e `/fiapx/borda/*` e o log group da API. O `verificar-orfaos.sh` os lista à parte e não falha por eles.
- Tudo o mais é efêmero e precisa ser destrutível sem passo manual: secrets com `recovery_window_in_days = 0`, ECR com `force_delete` e log groups criados pelo Terraform com retenção curta.
- Destruir uma persistente é manual: `scripts/destruir-stack.sh <stack> --persistente`.
- Os secrets persistentes são gravados por script, com o valor pela entrada padrão, nunca pelo Terraform.

## Git e pull requests

- Branches curtas `feat/`, `fix/`, `chore/`, `docs/` e `test/`.
- Conventional Commits em português, no imperativo, resumo com até 50 caracteres.
- Só squash merge: o título do PR vira a mensagem do commit e segue a mesma regra.
- Toda mudança entra por PR com os checks verdes; o merge é feito por uma pessoa.
