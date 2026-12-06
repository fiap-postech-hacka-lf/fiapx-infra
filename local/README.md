# Ambiente local

Dependências dos serviços em contêineres. Os serviços Java e o frontend rodam fora do compose. Nada aqui usa a conta da AWS.

| Componente | Porta no host |
|---|---|
| LocalStack 4.14.0 (S3, SQS, SNS, DynamoDB, Secrets Manager, SSM) | 4566 |
| Postgres 17 do Vídeos (banco `videos`, usuário e senha `postgres`) | 5433 |
| Mailpit (SMTP e interface web) | 1025 e 8025 |

## Uso

Precisa de Docker com Compose v2, `jq`, `curl` e `openssl`.

```bash
cd local
./jwt/gerar-chaves-dev.sh          # uma vez
docker compose up -d --wait
./verificar.sh                     # com os servicos parados; leva de 1 a 2 minutos
```

Depois, no repositório de um serviço:

```bash
./mvnw spring-boot:run -Dspring-boot.run.profiles=local
curl -H "Authorization: Bearer $(../fiapx-infra/local/jwt/gerar-token-dev.sh)" localhost:8081/api/videos
```

E-mails capturados: <http://localhost:8025>.

Para recomeçar do zero: `docker compose down -v`. O LocalStack não persiste nada: os scripts de `localstack/init/ready.d/` recriam tudo a cada subida.

## O que os scripts criam

| Script | Recursos |
|---|---|
| `01-mensageria.sh` | Tópicos, as 4 filas com as DLQs e as assinaturas raw com filtro por `type` |
| `02-s3.sh` | Bucket `fiapx-videos-000000000000` (CORS, expiração em 7 dias e aviso de upload) |
| `03-dynamodb.sh` | Tabela `fiapx-notificacoes` |
| `04-ssm-secrets.sh` | `/fiapx/mensageria/*-arn` e o secret `fiapx-notificacao-smtp` (Mailpit) |

Os nomes e valores seguem o [catálogo de eventos](https://github.com/fiap-postech-hacka-lf/fiapx-arquitetura/blob/main/docs/contratos/eventos.md).

## Tokens

`jwt/gerar-token-dev.sh [sub]` imprime um access token de 1 hora no formato do Cognito (`iss=http://localhost/fiapx-local`, `token_use=access`, `client_id=fiapx-local`), assinado pela chave de desenvolvimento. As chaves `*.pem` são ignoradas pelo git e só valem no perfil `local`.
