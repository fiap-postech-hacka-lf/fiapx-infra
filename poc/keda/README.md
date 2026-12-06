# PoC do KEDA (T3.02, QF3-03)

Roda na Janela 1, depois do `smoke-borda.sh`: `poc/keda/rodar.sh`.

Prova que o operador do KEDA lê a fila SQS com a credencial do nó (LabRole pelo IMDS, hop
limit 2) e escala `poc-consumidor` de 0 a 3 e de volta a 0.

| Plano | Autenticação | Quando |
|---|---|---|
| A (padrão) | `TriggerAuthentication` com `podIdentity.provider: aws`, sem `roleArn` | primeiro |
| B (`--plano-b`) | `secretTargetRef` com as 3 chaves do Academy (`awsSessionToken` incluído) | só se o A falhar |
| C | HPA por CPU no Processador (ADR-H-05), com a fila como evidência de "sem perda" | se o B também falhar |

O plano B grava um Secret com credenciais temporárias no namespace `fiapx-poc`; o namespace
é removido no fim. Efeitos na AWS: cria e apaga a fila `fiapx-poc-keda`.

Aceite: `PASS` no fim da saída (`poc/keda/saida-j1.txt`, não versionada: copiar para
`evidencias/F3/` do planejamento) e a escolha anotada para a T5.09.
