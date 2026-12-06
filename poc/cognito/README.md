# PoC do Cognito no Academy (T3.05)

Resultado em 2026-12-06, no pool `fiapx-usuarios` (stack `terraform/identidade`). Nenhum
segredo, token ou e-mail aparece aqui.

## Roteiro

1. **Cadastro real** (`sign-up` e `confirm-sign-up`, `--no-sign-request`, client `fiapx-frontend`).
2. **Login e claims**: `scripts/token-teste.sh 01` e `--id`, payload decodificado.
3. **Resource Server com token real**: `fiapx-videos` local com `COGNITO_ISSUER` e
   `COGNITO_CLIENT_IDS` (os dois clients), sem o perfil `local`.
4. **`AdminGetUser`** com a role da sessão do Lab.
5. **Pool com a sessão do Lab encerrada** (*End Lab*): JWKS e `initiate-auth` sem credencial.

## Resultados

| Item | Resultado |
|---|---|
| 1. Cadastro | OK. O código chegou em alguns segundos, de `no-reply@verificationemail.com` (`COGNITO_DEFAULT`); `confirm-sign-up` funcionou. O autocadastro por código (RF01) não precisa de interface |
| 2. Claims | Access token: `token_use=access`, `client_id`, `scope=aws.cognito.signin.user.admin`, `exp − iat = 3600`, **sem** `aud` e **sem** `email`. ID token: `aud`, `email`, `email_verified`, `token_use=id` |
| 3. Resource Server | `GET /api/videos`: sem token 401; **access token 404** (passou na autenticação; a rota ainda não existe); ID token 401; token do `gerar-token-dev.sh` 401 |
| 4. `AdminGetUser` | OK com a role `voclabs`: atributos `email`, `email_verified` e `sub`. Repetir de dentro de um pod (`LabRole`) na J1 |
| 5. Lab encerrado | `initiate-auth` (`USER_PASSWORD_AUTH`, client de testes) respondeu `AuthenticationResult`. JWKS: **a confirmar** |

## Decisões

- **F3-h (escopo na borda):** o `aws.cognito.signin.user.admin` vem no access token e não vem no
  ID token. As rotas protegidas do API Gateway podem exigi-lo e recusar o ID token já na borda.
- **QD-03:** o `AdminGetUser` devolve o `email`, então a Notificação obtém o e-mail pelo
  `sub`. O plano B da ADR-H-04 não é necessário.
- O Resource Server do Vídeos aceita só o access token dos dois clients.
