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
| GitHub, dashboard e Heroku | Conferir configuração e acessos |

Valide testes, PRs e critérios de aceite antes de considerar um card concluído.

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

## 3. Acompanhar o trabalho

Consulte o [Kanban do GitHub](https://github.com/users/Luan-prog-alt/projects/1) para responsáveis, prioridades e status. Abra a issue para conferir os critérios de aceite. Se o painel do GitHub Pages divergir, use o Kanban. As raias de arquivos estão no [manual dos agentes](AGENTS.md).

### Segurança e CI

CORE-03: revisar todas as ações protegidas pelo Pundit. Implementar `verify_authorized` e `verify_policy_scoped` conforme o tipo de ação, com exceções explícitas para páginas públicas, Devise e caminhos que não exigem autorização. Revisar `Host::BookingsController#show` (adicionar autorização explícita após conferir a policy) e caminhos de saída antecipada. Adicionar testes de acesso indevido e executar a suíte. Os callbacks detectam omissões; não substituem policies.

CORE-06: o projeto já possui `bin/ci` e `config/ci.rb`. Criar `.github/workflows/ci.yml` com Ruby 3.3.5, PostgreSQL e execução das verificações existentes em PRs e pushes para master: RuboCop, Bundler Audit, Importmap Audit, Brakeman, testes Rails e seeds em ambiente de teste. Não usar banco de produção na CI.

```bash
bin/ci
```

Critérios de aceite: CI executa em PR, falhas impedem merge após configurar checks obrigatórios, suíte passa e nenhum segredo é exposto. Manter o workflow Dashboard separado. Configurar proteção da master com PR, uma aprovação e checks obrigatórios após a primeira execução bem-sucedida. No Heroku, exigir CI aprovada antes do deploy automático, se disponível na integração.

### Painel e Heroku

Conferir colaboradores e acessos no GitHub, permissões do workflow Dashboard e publicação em `gh-pages` (Settings > Pages). Validar o login e a view Meus cards. O [plano](docs/PLAN.md#11-painel-do-projeto-github-pages-com-login) descreve como funciona o acesso ao painel.

Conferir o app Heroku existente, PostgreSQL, `RAILS_MASTER_KEY`, Procfile e deploy da master. Não criar outro app ou addon sem necessidade e autorização. O Postgres do Heroku é pago.

Contas administrativas e acessos ao painel têm provisionamentos próprios. Qualquer mudança de acesso exige autorização da equipe.

O pacote original usa um banco só, cache em memória e jobs async. Validar o deploy real, migrações e `/up`; em caso de falha, consultar `heroku logs --tail` no app correto.

## 4. Planejar a próxima entrega

Use o Kanban para selecionar ou retomar o card e o [plano](docs/PLAN.md) para conferir marcos e dependências. Valide os critérios da issue no fluxo real da aplicação antes de considerar o trabalho concluído.

## 5. Como usar a sua IA

Abra a pasta do Sabai na ferramenta. Agentes que leem o `AGENTS.md` recebem as regras do projeto. No Claude Code, use `CLAUDE.md` com `@AGENTS.md`.

Faça o pedido como faria a um colega. Por exemplo, “Ajusta o espaçamento do formulário de propriedade no celular”, “Planeja a integração do checklist com o booking” ou “Me explica como testar a autorização desse controller”. Informe seu card ou sua raia quando isso não estiver claro no contexto.

## 6. Rotina do time

- 09:00: standup de 10 minutos olhando o painel.
- 12:30: janela de merge dos PRs revisados e com CI aprovada.
- 17:30: merge, deploy e smoke test em produção.
- Antes de cada branch nova, com árvore limpa: `git switch master && git pull --ff-only && bin/rails db:migrate`.
- PRs pequenos, revisão por outro dev e atualização do card correspondente.

## Atualizar o índice de ajuda

Quando mudar a pergunta, as variantes `also_asked` ou a resposta em inglês em `config/faq.yml`, execute `bin/rails knowledge:reindex` no ambiente local com o PostgreSQL de desenvolvimento e a OpenAI configurados. A tarefa gera vetores só para entradas novas ou alteradas e remove os vetores substituídos. Alterações só nas traduções ou em `config/public_help.yml` dispensam reindexação.

No Heroku, o `Procfile` roda `knowledge:sync` na fase de release. Se precisar conferir ou recuperar o índice, faça isso após o release que contém o novo FAQ e substitua o nome do app no exemplo.

```sh
SABAI_HEROKU_APP=nome-do-app
heroku run --app "$SABAI_HEROKU_APP" "bin/rails runner 'abort %q(OpenAI indisponível) unless EmbeddingClient.configured?; puts KnowledgeIndex.stale_roles.inspect'"
heroku run --app "$SABAI_HEROKU_APP" bin/rails knowledge:reindex
heroku run --app "$SABAI_HEROKU_APP" "bin/rails runner 'puts KnowledgeIndex.stale_roles.inspect'"
```

Execute a reindexação manual se a primeira verificação listar perfis pendentes. A conferência final deve retornar `[]`. Enquanto houver perfil pendente, a busca por palavras continua disponível para ele.

## 7. Se algo der errado

| Sintoma | Causa provável | O que fazer |
|---|---|---|
| bin/setup falha no banco | PostgreSQL parado | Subir o Postgres e rodar novamente |
| Migration ou `db:schema:load` falha com `extension "vector" is not available`, e todas as migrations seguintes ficam paradas | pgvector ausente no Postgres que o app usa. O `brew install pgvector` só serve ao `postgresql@18` e ao `@19`: em versão anterior ele instala sem erro e a extensão não aparece | Ver a versão com `psql --version`. Com `@18` ou `@19`: `brew install pgvector`. Com versão anterior, compilar para ela (troque o número): `git clone --branch v0.8.7 https://github.com/pgvector/pgvector.git /tmp/pgvector && cd /tmp/pgvector && PG_CONFIG="$(brew --prefix postgresql@15)/bin/pg_config" make install`. Postgres.app já traz o pgvector; no Linux, `sudo apt install postgresql-16-pgvector`. Reiniciar o Postgres, conferir com `psql -d postgres -c "select name from pg_available_extensions where name = 'vector'"` e rodar `bin/rails db:migrate` |
| Migration falha com `permission denied to create extension "vector"` | O usuário do banco local não é superusuário | Criar a extensão uma vez como `postgres`: `psql -U postgres -d sabai_development -c "CREATE EXTENSION IF NOT EXISTS vector;"` e rodar `bin/rails db:migrate` de novo |
| Assistente responde só por palavras | `OPENAI_API_KEY` ausente ou vetores não gerados | Opcional em desenvolvimento. Para ligar a busca semântica, pôr a chave no `.env` local e rodar `bin/rails knowledge:reindex` |
| Chat da landing (`/ask`) responde só com entradas prontas | `OPENAI_API_KEY` ausente, teto diário atingido ou `VISITOR_CHAT_DAILY_CALLS=0` | Opcional em desenvolvimento. O teto padrão é 300 chamadas por dia; o painel do admin mostra o uso de hoje |
| master.key ausente | Chave não compartilhada | Obter a chave correspondente com segurança |
| Dashboard verde, mas sem site | Secret ou Pages não configurado | Conferir a seção Painel e Heroku |
| Workflow falha ao publicar gh-pages | Permissão de escrita | Conferir Settings > Actions e permissões do workflow |
| Card não muda de status | Branch sem código ou PR sem referência adequada | Conferir o Status no Kanban e a integração do painel |
| CI falha | Teste, lint, segurança ou ambiente | Ler logs, corrigir na branch e executar novamente |
| Pundit acusa autorização ausente | Ação sem authorize/policy_scope | Revisar policy e callback; não desabilitar a verificação para esconder erro |
| git pull reclama de históricos sem relação | Trabalho iniciado a partir do zip | Clonar repo oficial e transportar apenas alterações necessárias |
