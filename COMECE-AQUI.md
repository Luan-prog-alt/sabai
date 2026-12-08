# Comece aqui: como dar andamento ao Sabai

Guia de continuidade do projeto Rails do Le Wagon, atualizado em 08/12/2026 para uma equipe de **3 desenvolvedores**. Kickoff: 07/12/2026 (D1). Demo: 18/12/2026 (D10).

## 1. Estado atual do projeto

O projeto já possui implementação de models, autenticação, roles, policies, propriedades, disponibilidade e fluxo de bookings. Não reinicie o projeto a partir do zip nem recrie issues existentes.

| Área | Próximo passo |
|---|---|
| Rails, PostgreSQL, Devise | Validar ambiente e testes |
| Booking, propriedades e disponibilidade | Conferir critérios de aceite e completar pendências |
| Pundit | Revisar authorize, policy_scope e adicionar verificações |
| CI | Integrar bin/ci ao GitHub Actions |
| Host e Cleaner | Completar telas, dashboards e fluxos |
| IA, reviews e fotos | Implementar ou completar conforme critérios originais |
| GitHub, dashboard e Heroku | Conferir configuração real e atualizar para três devs |

A existência de código não comprova que um card está concluído. Validar testes, PRs e critérios de aceite antes de fechar issues.

## 2. Antes de começar

Cada dev deve trabalhar no repositório oficial, não no zip.

```bash
ruby -v          # 3.3.5
psql --version
node -v          # 18 ou mais, para o painel
gh auth status
heroku --version
git status
git remote -v
```

Com a árvore de trabalho limpa:

```bash
git switch master
git pull --ff-only origin master
bin/setup --skip-server
bin/rails test
```

Para rodar o app: `bin/rails server`. Confira a home e `/users/sign_up`.

Não execute `git init`, não recrie o repositório e não apague `config/credentials.yml.enc`. Se faltar `config/master.key`, obtenha a chave correspondente de forma segura com o responsável. Nunca envie segredos para o GitHub ou para uma IA.

## 3. Reorganizar o time e o Kanban

### Passo 1: levantar o progresso real

```bash
gh issue list --state all --limit 100 --json number,title,state,assignees,labels
gh pr list --state all --limit 100
```

Preserve números, códigos, comentários, PRs e autoria das issues concluídas. Para cards parcialmente implementados, mantenha o checklist original e marque apenas critérios comprovados. Redistribua as issues pendentes ou em andamento; não reabra cards concluídos sem motivo.

### Passo 2: definir os três responsáveis

| Perfil | Função | Raia de arquivos |
|---|---|---|
| DEV 01 | Foundation, Security & Booking Core | `db/`, `config/`, `.github/`, `docs/`, `app/models/user.rb`, `app/models/booking.rb`, `app/policies/`, `app/controllers/application_controller.rb`, admin base/overview/bookings, serviços de elegibilidade |
| DEV 02 | Host, Design & IA | `app/controllers/host/`, `app/views/host/`, `app/views/layouts/`, `app/views/pages/`, `app/models/property.rb`, `app/models/review.rb`, serviços de recomendação e fallback, admin hosts/propriedades, estilos de layout e host |
| DEV 03 | Cleaner & Booking Operations | `app/controllers/cleaner/`, `app/views/cleaner/`, `app/views/shared/`, `app/models/availability.rb`, `app/models/task.rb`, admin cleaners, estilos de componentes e cleaner |

Testes acompanham a funcionalidade de cada dev. Mudanças em arquivos compartilhados (booking.rb, routes.rb, migrations, imports e estilos globais) precisam ser combinadas com o dono da raia. DEV 03 coordena alterações de conclusão do booking com DEV 01; DEV 02 coordena elegibilidade e contratos dos serviços de IA com DEV 01.

### Passo 3: atualizar documentação e issues

Em uma branch de reorganização, atualizar `AGENTS.md`, `docs/PLAN.md` e `docs/dashboard/plan.json`: preencher `name` e `github` dos três membros, atualizar `role`, `mission`, `owns`, responsáveis das issues e referências ao DEV 04 (inclusive kickoff). Revisar também referências em `docs/PRODUCT.md` e no dashboard. Este guia define a nova divisão; os demais arquivos precisam ser sincronizados antes de usar a automação.

| Card anteriormente do DEV 04 | Novo dono |
|---|---|
| BOOK-01 | DEV 01 |
| BOOK-02 | DEV 01 |
| BOOK-03 | DEV 03 |
| AI-01 | DEV 02 |
| AI-02 | DEV 02 |
| ADM-04 | DEV 01 |
| QA-04 | DEV 03 |

Adicionar CORE-06 (CI, P0) ao plano e ao backlog. Manter os 33 cards originais: total planejado de 34 cards, incluindo CI.

Atualizar assignees e a indicação de Owner no corpo das issues pendentes, sem substituir seus checklists. No GitHub Projects, usar Status (Backlog, To Do, In Progress, In Review, Done), Assignees e, se útil, Workstream. Criar uma view geral e três views filtradas por responsável. Adicionar as issues existentes ao Project, sem duplicá-las.

```bash
node docs/dashboard/seed.mjs          # simulação
node docs/dashboard/seed.mjs --apply  # somente após revisar o plano
```

O seed pula códigos existentes, inclusive issues fechadas: não atualiza responsáveis, corpos ou status de cards já criados. Essas alterações devem ser feitas nas issues existentes pelo GitHub ou gh CLI. Conferir se o dashboard reflete os novos responsáveis.

### Passo 4: segurança e CI (prioridade imediata)

CORE-03: revisar todas as ações protegidas pelo Pundit. Implementar `verify_authorized` e `verify_policy_scoped` conforme o tipo de ação, com exceções explícitas para páginas públicas, Devise e caminhos que não exigem autorização. Revisar `Host::BookingsController#show` (adicionar autorização explícita após conferir a policy) e caminhos de saída antecipada. Adicionar testes de acesso indevido e executar a suíte. Os callbacks detectam omissões; não substituem policies.

CORE-06: o projeto já possui `bin/ci` e `config/ci.rb`. Criar `.github/workflows/ci.yml` com Ruby 3.3.5, PostgreSQL e execução das verificações existentes em PRs e pushes para master: RuboCop, Bundler Audit, Importmap Audit, Brakeman, testes Rails e seeds em ambiente de teste. Não usar banco de produção na CI.

```bash
bin/ci
```

Critérios de aceite: CI executa em PR, falhas impedem merge após configurar checks obrigatórios, suíte passa e nenhum segredo é exposto. Manter o workflow Dashboard separado. Configurar proteção da master com PR, uma aprovação e checks obrigatórios após a primeira execução bem-sucedida. No Heroku, exigir CI aprovada antes do deploy automático, se disponível na integração.

### Passo 5: painel e Heroku

Conferir colaboradores e acessos no GitHub. Atualizar o secret `DASHBOARD_USERS` para os três integrantes (uma linha `usuario-do-github:senha`, senha exclusiva de pelo menos 12 caracteres). Remover acessos antigos quando autorizado; nunca colocar senhas em arquivos ou conversas. Conferir permissões do workflow Dashboard e publicação em `gh-pages` (Settings > Pages). Executar o workflow e testar o login e a view Meus cards.

Conferir o app Heroku existente, PostgreSQL, `RAILS_MASTER_KEY`, Procfile e deploy da master. Não criar outro app ou addon sem necessidade e autorização. O Postgres do Heroku é pago.

Revisar `db/seeds.rb` e as config vars `SABAI_ADMIN_1_EMAIL`/`SABAI_ADMIN_1_PASSWORD` até o terceiro par. O seed original prevê quatro pares; remover o quarto do planejamento não revoga uma conta já criada. Revisar a conta antiga e seus acessos explicitamente antes de qualquer alteração. Não rodar seeds destrutivos em produção.

O pacote original usa um banco só, cache em memória e jobs async. Validar o deploy real, migrações e `/up`; em caso de falha, consultar `heroku logs --tail` no app correto.

## 4. Ordem dos cards

Cada dev trabalha em um card por vez, pulando os já concluídos e retomando os parcialmente implementados. Os critérios de aceite originais estão nas issues e em `docs/dashboard/plan.json`.

| Dev | Sequência |
|---|---|
| DEV 01 (13 cards) | KICK-01 → CORE-01 → CORE-04 → CORE-02 → CORE-03 → CORE-06 → BOOK-01 → BOOK-02 → ADM-01 → ADM-04 → ADM-05 → CORE-05 → QA-01 |
| DEV 02 (11 cards) | UI-01 → HOST-01 → HOST-02 → HOST-03 → HOST-04 → AI-01 → AI-02 → HOST-05 → ADM-02 → QA-02 → QA-05 |
| DEV 03 (10 cards) | UI-02 → CLN-01 → CLN-02 → BOOK-03 → CLN-03 → CLN-04 → CLN-05 → ADM-03 → QA-03 → QA-04 |

| Dias | Fase | Só passa de fase quando |
|---|---|---|
| D1–D2 · 07–08/12 | Foundation | Todos rodam o app, logam como host e cleaner, master no Heroku com seeds; segurança e CI encaminhadas |
| D3–D5 · 09–11/12 | Vertical slice | Em produção: host cadastra propriedade e pede limpeza; cleaner vê e aceita |
| D6–D8 · 14–16/12 | Features | Checklist, conclusão, review, recomendação por IA e dashboards com dados reais |
| D9 · 17/12 | QA e freeze | Code freeze às 15:00; depois disso só correção de bug |
| D10 · 18/12 | Demo | Demo ao vivo em produção, com roteiro ensaiado |

O que destrava o quê:

- CORE-02 (schema e models) e CORE-03 (roles e Pundit) precedem os controllers de host e cleaner.
- BOOK-01 precede HOST-02 e CLN-02.
- BOOK-02 precede HOST-02 e AI-01.
- BOOK-03 precede a finalização de CLN-04.
- UI-01 e UI-02 devem combinar tokens e componentes antes de alterações globais.
- QA é compartilhado; manter QA cruzado entre host e cleaner e validar IA/concorrência.

Priorizar P0. Cards P1 entram conforme disponibilidade, sem comprometer a demo. A divisão é de responsabilidade, não uma afirmação de que todos os cards ainda estão pendentes.

## 5. Como usar a sua IA

Abra a pasta do projeto na ferramenta. Ferramentas que leem `AGENTS.md` automaticamente já recebem as regras; no Claude Code, use `CLAUDE.md` com `@AGENTS.md`.

```text
Você vai me ajudar no projeto Sabai, um app Rails 8 de um bootcamp, com três desenvolvedores e demo em 18/12/2026.

Antes de qualquer coisa, leia nesta ordem:
1. COMECE-AQUI.md
2. AGENTS.md
3. docs/PLAN.md
4. docs/dashboard/plan.json

Como trabalhar:
- Meu perfil no time é DEV __ e o card atual é ________ (código da issue).
- Confira a implementação existente, git status e critérios de aceite antes de alterar código.
- Se os documentos ainda divergirem sobre os responsáveis, avise antes de editar arquivos.
- Faça um passo por vez. Antes de cada passo, diga o que vai fazer; depois, mostre como conferir.
- Só altere arquivos da minha raia. Se precisar mexer na raia de outro dev, pare e me avise.
- Trabalhe na branch feature/CODIGO-descricao. Nunca faça push na master.
- Siga os critérios de aceite da issue; não invente funcionalidade fora do escopo de docs/PLAN.md.
- Controller fino, regra de negócio no model e autorização Pundit nas ações protegidas.
- O status do booking só muda por accept!, decline!, start!, complete! e cancel!.
- Nunca escreva chave, senha ou token em código, seed ou commit. Use .env e config vars do Heroku.
- Antes de abrir PR: bin/rails test e bin/ci passando, sem código de debug. Use Closes #n apenas se todos os critérios do card estiverem atendidos; caso contrário, use Refs #n.
- Pergunte antes de criar migration, apagar arquivo ou executar comandos que alterem Heroku ou GitHub.

Comece dizendo o estado atual do card, o que já está implementado e o próximo passo.
```

## 6. Rotina do time

- 09:00: standup de 10 minutos olhando o painel.
- 12:30: janela de merge dos PRs revisados e com CI aprovada.
- 17:30: merge, deploy e smoke test em produção.
- Antes de cada branch nova, com árvore limpa: `git switch master && git pull --ff-only && bin/rails db:migrate`.
- Migration: avise o time antes, uma pessoa por vez, e nunca edite uma migration já mergeada.
- PRs pequenos, revisão por outro dev e atualização do card correspondente.

## 7. Se algo der errado

| Sintoma | Causa provável | O que fazer |
|---|---|---|
| bin/setup falha no banco | PostgreSQL parado | Subir o Postgres e rodar novamente |
| master.key ausente | Chave não compartilhada | Obter a chave correspondente com segurança |
| Dashboard verde, mas sem site | Secret ou Pages não configurado | Conferir passo 5 |
| Workflow falha ao publicar gh-pages | Permissão de escrita | Conferir Settings > Actions e permissões do workflow |
| Card não muda de status | Branch sem código ou PR sem referência adequada | Conferir branch, PR e integração do painel |
| Seed não atualiza responsável | Código já existe | Editar issue existente, sem duplicar |
| CI falha | Teste, lint, segurança ou ambiente | Ler logs, corrigir na branch e executar novamente |
| Pundit acusa autorização ausente | Ação sem authorize/policy_scope | Revisar policy e callback; não desabilitar a verificação para esconder erro |
| git pull reclama de históricos sem relação | Trabalho iniciado a partir do zip | Clonar repo oficial e transportar apenas alterações necessárias |
