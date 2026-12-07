# Sabai

Sabai conecta hosts de aluguel por temporada a cleaners, com uma IA assistiva que sugere o melhor cleaner para cada limpeza. Projeto final do Le Wagon: kickoff em 07/12/2026, demo em 18/12/2026.

## Rodar localmente

Requisitos: Ruby 3.3.5, PostgreSQL e Node (só para o painel do projeto).

```bash
bin/setup        # instala gems, cria e migra o banco
bin/dev          # ou: rails s  -> http://localhost:3000
bin/rails test
```

## Onde está cada coisa

| Arquivo | Para quê |
|---|---|
| [COMECE-AQUI.md](COMECE-AQUI.md) | Passo a passo para criar o repo oficial, o backlog, o painel e o Heroku, e o prompt para a IA |
| [docs/PLAN.md](docs/PLAN.md) | Escopo, user stories, schema, rotas, agenda dos 10 dias e checklist do Day 01 |
| [docs/PRODUCT.md](docs/PRODUCT.md) | Funções do produto por perfil (host, cleaner, admin master) |
| [AGENTS.md](AGENTS.md) | Regras do time e dos agentes de IA, e a raia de arquivos de cada dev |
| [docs/dashboard/](docs/dashboard/) | Painel do projeto (GitHub Pages com login) e o backlog em `plan.json` |

## Fluxo de trabalho

Um card por vez: branch `feature/CODIGO-descricao`, PR com `Closes #n` e 1 review. Ninguém faz push direto na `master`. Detalhes em [AGENTS.md](AGENTS.md).

Rails app generated with [lewagon/rails-templates](https://github.com/lewagon/rails-templates), created by the [Le Wagon coding bootcamp](https://www.lewagon.com) team.
