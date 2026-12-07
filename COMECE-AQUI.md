# Comece aqui: como dar andamento ao Sabai a partir deste zip

Guia para quem vai criar o repositório oficial do time e para a IA que essa pessoa usar (Claude, Cursor, Copilot, ChatGPT). Siga na ordem. Cada passo traz o comando e como saber que deu certo.

Datas: kickoff 07/12/2026 (D1), demo 18/12/2026 (D10).

## 1. O que tem neste pacote

| Já está pronto | Ainda falta (é o que este guia cobre) |
|---|---|
| App Rails 8.1 com PostgreSQL, Devise, Bootstrap e simple_form (template do Le Wagon) | Repositório oficial no GitHub |
| Home e telas de login/cadastro funcionando | Colaboradores e proteção da `master` |
| `docs/PLAN.md`: escopo, user stories, schema, rotas, agenda dos 10 dias | Nomes do time em `docs/dashboard/plan.json` |
| `docs/PRODUCT.md`: funções por perfil (host, cleaner, admin master) | Backlog: 33 issues, 13 labels, 4 milestones |
| `AGENTS.md`: regras do time e raia de arquivos de cada dev | Painel publicado no GitHub Pages |
| `docs/dashboard/`: painel do projeto com login e o backlog em `plan.json` | App no Heroku |
| `Procfile` e configuração de produção já ajustados para o Heroku | Models, controllers e telas do produto (os cards) |

O zip **não** traz histórico do Git, `.env` nem `config/master.key`. Isso é de propósito: segredo não viaja em zip. O passo 3 gera uma chave nova.

## 2. Antes de começar

Confira as versões. Se algum comando falhar, instale antes de seguir.

```bash
ruby -v          # 3.3.5
psql --version   # PostgreSQL rodando
node -v          # 18 ou mais (só para o painel)
gh auth status   # logado na conta que será dona do repo
heroku --version
```

## 3. Passo a passo

### Passo 1: descompactar e rodar

```bash
unzip sabai-2026-12-07.zip && cd sabai
bin/setup --skip-server
bin/rails server
```

Deu certo quando: `http://localhost:3000` abre a home e `/users/sign_up` abre o cadastro.

### Passo 2: iniciar o Git na branch `master`

Todos os docs e o painel assumem `master` (padrão do Le Wagon). Não use `main`.

```bash
git init -b master
```

### Passo 3: gerar credenciais novas

O arquivo `config/credentials.yml.enc` do zip foi cifrado com uma chave que não veio junto. Gere um par novo:

```bash
rm config/credentials.yml.enc
EDITOR=true bin/rails credentials:edit
```

Deu certo quando: aparece `File encrypted and saved.` e existe `config/master.key`. Esse arquivo fica só na sua máquina e no Heroku; o `.gitignore` já o protege.

### Passo 4: primeiro commit e repositório no GitHub

```bash
git add -A
git status --short | grep -E "master.key|\.env" ; echo "nada acima = ok"
git commit -m "chore: initial Sabai project (Rails, docs, dashboard)"
gh repo create sabai --public --source=. --remote=origin --push
```

Por que público: no plano gratuito do GitHub, Pages (o painel) e proteção de branch só funcionam em repositório público. O painel tem login próprio; as issues e o código ficam visíveis.

Deu certo quando: `gh repo view --web` abre o repo com os arquivos e a aba Actions mostra o workflow **Dashboard** verde, com o aviso de que falta o secret (esperado).

### Passo 5: colaboradores e proteção da `master`

```bash
gh api -X PUT 'repos/{owner}/{repo}/collaborators/USUARIO-DO-COLEGA'
```

Repita para os outros três devs; cada um aceita o convite por e-mail. Depois, em Settings › Branches, crie uma regra para `master`: exigir pull request com 1 aprovação.

### Passo 6: dizer quem é quem

Abra `docs/dashboard/plan.json` e preencha `name` e `github` dos quatro itens de `team`. Quem cria o repo e o Heroku costuma ser o DEV 01 (Foundation & Deploy).

| Perfil | Função | Arquivos que só esse dev altera |
|---|---|---|
| DEV 01 | Foundation & Deploy | `db/`, `config/`, `app/models/user.rb`, `app/policies/`, base do admin, `.github/`, `docs/` |
| DEV 02 | Host | `app/controllers/host/`, `app/views/host/`, `app/views/layouts/`, `property.rb`, `review.rb` |
| DEV 03 | Cleaner | `app/controllers/cleaner/`, `app/views/cleaner/`, `app/views/shared/`, `availability.rb` |
| DEV 04 | Booking & IA | `booking.rb`, `task.rb`, `app/services/`, `test/models/` |

Commit e push desse arquivo direto na `master` (é o último push direto; depois disso, só PR).

### Passo 7: criar o backlog

```bash
node docs/dashboard/seed.mjs           # simulação: lista 50 itens, não altera nada
node docs/dashboard/seed.mjs --apply   # cria labels, milestones e as 33 issues
```

Deu certo quando: a aba Issues mostra 33 issues com título `[CODIGO] ...`, cada uma atribuída ao seu dono. Pode rodar de novo: o script pula o que já existe.

### Passo 8: ligar o painel

1. Cada dev escolhe uma senha de 12 caracteres ou mais, só para o painel.
2. Settings › Secrets and variables › Actions › New repository secret, nome `DASHBOARD_USERS`, uma linha por dev no formato `usuario-do-github:senha`. Nunca coloque essas senhas em arquivo, commit ou conversa com IA.
3. Settings › Actions › General › Workflow permissions › Read and write.
4. Aba Actions › Dashboard › Run workflow. Ele cria a branch `gh-pages`.
5. Settings › Pages › Deploy from a branch › `gh-pages` › `/ (root)`.

Deu certo quando: `https://SEU-USUARIO.github.io/sabai/` pede login e, depois de entrar, mostra "Meus cards".

### Passo 9: Heroku

```bash
heroku create sabai-NOME-DO-TIME --region us
heroku addons:create heroku-postgresql:essential-0
heroku config:set RAILS_MASTER_KEY=$(cat config/master.key)
git push heroku master
heroku open
```

O `Procfile` roda `bin/rails db:migrate` a cada deploy. Depois ligue o deploy automático da `master` no painel do Heroku (aba Deploy › GitHub).

Para criar os quatro admins, defina `SABAI_ADMIN_1_EMAIL`/`SABAI_ADMIN_1_PASSWORD` até `SABAI_ADMIN_4_EMAIL`/`SABAI_ADMIN_4_PASSWORD` em `.env` local ou nas config vars do Heroku e rode `bin/rails db:seed`. Sem esses pares, o seed não cria contas admin.

O plano de Postgres do Heroku é pago; confira o que a aula do Le Wagon recomenda antes de criar.

Sobre a configuração de produção: o Rails 8 vem com três bancos extras (cache, fila e cable) que o Heroku não tem. Este pacote já usa um banco só, com cache em memória e jobs `async`. Isso foi testado localmente em modo produção (migração, home, cadastro e `/up` respondem), mas **não** em um deploy real no Heroku. Se o release falhar, leia `heroku logs --tail` e mostre o erro para a IA.

### Passo 10: liberar o time

Avise o grupo. Cada dev roda:

```bash
git clone git@github.com:SEU-USUARIO/sabai.git && cd sabai
bin/setup --skip-server
```

Ninguém trabalha a partir do zip depois deste ponto. O painel só enxerga o que está no repositório.

## 4. Ordem dos cards

Cada dev faz um card por vez, do início ao fim, nesta sequência. O detalhe (user story e critérios de aceite) está na issue e em `docs/dashboard/plan.json`.

| Dev | Sequência |
|---|---|
| DEV 01 | KICK-01 → CORE-01 → CORE-04 → CORE-02 → CORE-03 → ADM-01 → ADM-05 → CORE-05 → QA-01 |
| DEV 02 | UI-01 → HOST-01 → HOST-02 → HOST-03 → HOST-04 → HOST-05 → ADM-02 → QA-02 → QA-05 |
| DEV 03 | UI-02 → CLN-01 → CLN-02 → CLN-03 → CLN-04 → CLN-05 → ADM-03 → QA-03 |
| DEV 04 | BOOK-01 → BOOK-02 → BOOK-03 → AI-01 → AI-02 → ADM-04 → QA-04 |

| Dias | Fase | Só passa de fase quando |
|---|---|---|
| D1–D2 · 07–08/12 | Foundation | Todos rodam o app, logam como host e cleaner, e a `master` está no Heroku com seeds |
| D3–D5 · 09–11/12 | Vertical slice | Em produção: host cadastra propriedade e pede limpeza; cleaner vê e aceita |
| D6–D8 · 14–16/12 | Features | Checklist, conclusão, review, recomendação por IA e dashboards com dados reais |
| D9 · 17/12 | QA e freeze | Code freeze às 15:00; depois disso só correção de bug |
| D10 · 18/12 | Demo | Demo ao vivo em produção, com roteiro ensaiado |

O que destrava o quê:

- **CORE-02** (schema e models) vem antes de quase tudo. É a prioridade do D1 e D2.
- **CORE-03** (roles e Pundit) vem antes dos controllers de host e cleaner.
- **BOOK-01** (regras do booking) vem antes de HOST-02 e CLN-02.
- **BOOK-02** (cleaners elegíveis) vem antes de HOST-02 e AI-01.

Os passos 1 a 9 deste guia cobrem boa parte de KICK-01, CORE-01 e CORE-04.

## 5. Como usar a sua IA

Abra a pasta do projeto na ferramenta e cole o texto abaixo como primeira mensagem. Ferramentas que leem `AGENTS.md` sozinhas (Codex, Cursor e outras) já pegam as regras; no Claude Code, crie um `CLAUDE.md` com uma linha `@AGENTS.md` para o mesmo efeito.

```text
Você vai me ajudar no projeto Sabai, um app Rails 8 de um bootcamp (demo em 18/12/2026).

Antes de qualquer coisa, leia nesta ordem:
1. COMECE-AQUI.md
2. AGENTS.md
3. docs/PLAN.md
4. docs/dashboard/plan.json

Como trabalhar:
- Meu perfil no time é DEV __ e o card atual é ________ (código da issue).
- Faça um passo por vez. Antes de cada passo, diga o que vai fazer; depois, mostre como conferir.
- Só altere arquivos da minha raia (tabela em AGENTS.md). Se precisar mexer na raia de outro dev, pare e me avise.
- Trabalhe na branch feature/CODIGO-descricao. Nunca faça push na master.
- Siga os critérios de aceite da issue; não invente funcionalidade fora do escopo de docs/PLAN.md.
- Controller fino, regra de negócio no model, e todo controller autoriza com Pundit.
- O status do booking só muda por accept!, decline!, start!, complete! e cancel!.
- Nunca escreva chave, senha ou token em código, seed ou commit. Use .env e as config vars do Heroku.
- Antes de eu abrir o PR: bin/rails test passando, sem código de debug, e PR com "Closes #n".
- Pergunte antes de: criar migration, apagar arquivo, rodar comando no Heroku ou no GitHub.

Comece me dizendo, em poucas linhas, o estado atual do projeto e qual é o próximo passo.
```

Para os passos deste guia (antes de existir card), troque a linha do perfil por: "Estou no passo __ do COMECE-AQUI.md".

## 6. Rotina do time

- 09:00: standup de 10 minutos olhando o painel.
- 12:30: janela de merge dos PRs revisados.
- 17:30: merge, deploy e alguém percorre o fluxo em produção.
- Antes de cada branch nova: `git switch master && git pull && bin/rails db:migrate`.
- Migration: avise o time antes, uma pessoa por vez, e nunca edite uma migration já mergeada.

## 7. Se algo der errado

| Sintoma | Causa provável | O que fazer |
|---|---|---|
| `bin/setup` falha no banco | PostgreSQL parado | Suba o Postgres e rode de novo |
| `cat: config/master.key: No such file` no passo 9 | Pulou o passo 3 | Rode o passo 3 e repita o `heroku config:set` |
| Workflow Dashboard verde, mas sem site | Falta o secret `DASHBOARD_USERS` | Passo 8 |
| Workflow falha em "Publicar na gh-pages" | Permissão de escrita do Actions | Passo 8, item 3 |
| Página do painel dá 404 | Pages não configurado ou repo privado | Passo 8, item 5; repo precisa ser público no plano gratuito |
| Card não muda de status no painel | Branch sem o código do card ou PR sem `Closes #n` | Renomeie a branch ou edite a descrição do PR |
| `git pull` reclama de históricos sem relação | Alguém trabalhou a partir do zip | Clone o repo de novo e copie só os arquivos alterados |
