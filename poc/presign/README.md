# PoC da URL pré-assinada (T3.09)

Rodada em 2026-12-06.

## Como repetir
1. `terraform -chdir=poc/presign/terraform init` (backend: key `fiapx-infra/poc-presign/terraform.tfstate`) e `apply`.
2. `poc/presign/parte-a.sh` (curl). Navegador: `python3 -m http.server 5173 --bind 127.0.0.1 -d poc/presign`, abrir `pagina.html` e colar a saída do `gerar-url.sh`.
3. Com o cluster ligado: `poc/presign/parte-b.sh` (~17 min).
4. Esvaziar o bucket (`aws s3 rm s3://fiapx-poc-<conta> --recursive`) e `terraform destroy`.

## Resultados

| # | Teste | Resultado |
|---|---|---|
| 1 | PUT de 500 MiB pelo navegador | 200 em 28,4 s (~148 Mbit/s) |
| 2 | PUT com tamanho diferente do assinado (CA02.7) | 403 `SignatureDoesNotMatch`, maior e menor |
| 3 | POST com `content-length-range` | 204 dentro da faixa (500 MiB em 28,0 s); 400 `EntityTooLarge` e `EntityTooSmall` fora |
| 4 | `If-None-Match: *` assinado | sem o cabeçalho: 403; 2º PUT: 412; preflight 200 (outra origem: 403) |
| 5 | `ObjectCreated` → SQS com SSE-SQS | chave e tamanho na mensagem; `s3:TestEvent` presente |
| 6 | URL de 900 s gerada no pod (LabRole) | PUT e GET 200 em 60 s e 840 s; 403 `Request has expired` em 960 s |
| 7 | Limpeza | 8 recursos destruídos |

## Decisões
- **QF3-01: PUT.** O `S3Presigner` do SDK Java 2.59.7 não gera POST (conferido no jar) e o PUT recusa outro tamanho.
- **QF3-02: assinar `If-None-Match: *`** e liberar o cabeçalho no CORS. O 412 só chega depois do envio completo do corpo (35 s com 500 MiB).
- A credencial do nó vence em horas e é renovada sozinha; uma URL assinada perto do vencimento dela vale menos que os 900 s (não observado: faltavam 6 h).

## Achado: `aws_s3_bucket` não funciona no Academy
Uma SCP nega `s3:GetBucketObjectLockConfiguration`, que o provider lê em todo `aws_s3_bucket`. O bucket é criado por `aws_cloudformation_stack` (ver `terraform/main.tf`); os demais recursos do S3 funcionam normalmente. Vale para o bucket de vídeos da F4.
