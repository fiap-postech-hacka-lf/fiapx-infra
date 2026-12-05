# fiapx-infra

Infraestrutura compartilhada do FIAP X (Hackathon SOAT Fase 5): EKS, borda, mensageria, reusable workflows, template de serviço e ambiente local.

A documentação de arquitetura fica no [`fiapx-arquitetura`](https://github.com/fiap-postech-hacka-lf/fiapx-arquitetura).

## Scripts

| Script | O que faz |
|---|---|
| `scripts/criar-repos.sh [--dry-run]` | Cria os 6 repositórios na org, aplica as configurações padrão e clona no workspace local |
| `scripts/aplicar-ruleset.sh <repo> [--dry-run] [--forcar]` | Aplica o ruleset `main-protegida` (`scripts/ruleset-main.json`) na `main`, depois de conferir os checks obrigatórios |

Os dois são idempotentes e precisam do `gh` autenticado com o escopo `admin:org`.

## Licença

[MIT](LICENSE).
