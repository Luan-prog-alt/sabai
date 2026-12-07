# Sabai: plano do projeto final

**Kickoff:** seg 07/12/2026 · **Demo:** sex 18/12/2026 · **10 dias úteis** · 4 devs · Rails MVC

> Uma frase: o host solicita uma limpeza para um checkout, o Sabai recomenda um cleaner, o cleaner aceita, executa o checklist e o host avalia. Os quatro devs são os admins master que acompanham tudo em `/admin`.

## 1. O que mudou em relação ao playbook

O playbook foi escrito para 15 dias úteis e 17 models. Temos 10 dias. O corte abaixo mantém a demo inteira e remove o que não aparece nela.

| Playbook | MVP | Por quê |
|---|---|---|
| 15 dias úteis | 10 dias, 4 gates | O prazo real é 18/12 |
| Account + Membership (multi-tenant) | `User.role` (host, cleaner ou admin) | Cada usuário tem uma conta só; `current_user.properties` já isola os dados |
| Reservation + CleaningRequest + Booking + BookingProposal | um model: **`Booking`** | No Figma o host pede direto para um cleaner. Recusou? Cria outro booking |
| AgentRun, AgentAction, AutomationRule, jobs, worker | um service síncrono: `CleanerRecommender` | Sem fila e sem dyno de worker. A IA só sugere; nada é gravado por ela |
| Payment, Notification, mensagens, mapa, auto-cleaning, Airbnb | fora (pós-MVP) | Preço é um campo do booking; "pago" é só texto na tela |
| `rails new -c sass` + RSpec | template Devise do Le Wagon + Minitest | É o que o desafio pede e o que os TAs suportam |
| Staging + production | só production no Heroku | Deploy automático da master; um ambiente a menos para manter |
| Board movido à mão | status deduzido de branch e PR | Ver seção 11 |

O que **não** foi cortado: Pundit, regras do booking no servidor, aprovação humana antes de qualquer contratação, fallback quando a IA falha, dados privados ocultos antes do aceite.

## 2. Escopo

**Dentro (P0):** cadastro com role · admin master (acesso restrito e os 4 admins) · propriedades · perfil e disponibilidade do cleaner · comparar cleaners disponíveis · solicitar limpeza · aceitar/recusar · checklist e conclusão · recomendação por IA com fallback · dashboards de host e cleaner.

**Se der tempo (P1):** review do host · fotos do relatório · telas do admin (visão geral, hosts, cleaners, bookings).

**Fora:** observabilidade do dev console do Figma (servidores, segurança, tokens, RAG), pagamento real, taxa de serviço, mensagens, notificações, mapa, auto-cleaning, calendário do Airbnb, reagendamento.

## 3. User stories (para o ticket do TA)

| # | Como… | eu quero… | Prioridade |
|---|---|---|---|
| 1 | visitante | me cadastrar como host ou cleaner | P0 |
| 2 | host | cadastrar minhas propriedades | P0 |
| 3 | cleaner | definir preço, bairros e horários de trabalho | P0 |
| 4 | host | ver os cleaners disponíveis para uma data e comparar | P0 |
| 5 | host | receber uma recomendação de cleaner com o motivo | P0 |
| 6 | host | solicitar a limpeza para o cleaner escolhido | P0 |
| 7 | cleaner | ver meus pedidos e aceitar ou recusar | P0 |
| 8 | cleaner | iniciar a limpeza, marcar o checklist e concluir | P0 |
| 9 | host | acompanhar o status da limpeza | P0 |
| 10 | host | avaliar a limpeza concluída | P1 |
| 11 | cleaner | enviar fotos do resultado | P1 |
| 12 | admin master | entrar em `/admin`, onde host e cleaner não entram | P0 |
| 13 | admin master | ver totais da plataforma e consultar hosts, cleaners e bookings | P1 |
| 14 | admin master | desativar um cleaner | P1 |

## 4. Banco de dados: 6 tabelas

Model principal: **`Booking`**.

```mermaid
erDiagram
  USERS ||--o{ PROPERTIES : "host tem"
  USERS ||--o{ AVAILABILITIES : "cleaner tem"
  USERS ||--o{ BOOKINGS : "cleaner recebe"
  PROPERTIES ||--o{ BOOKINGS : "tem"
  BOOKINGS ||--o{ TASKS : "tem"
  BOOKINGS ||--o| REVIEWS : "tem"

  USERS {
    string email
    string name
    integer role "0 host, 1 cleaner, 2 admin"
    boolean active "admin pode desativar"
    text bio "cleaner"
    integer price "cleaner, por limpeza"
    string neighborhoods "cleaner, array"
  }
  PROPERTIES {
    bigint user_id FK
    string name
    string address
    string neighborhood
    integer bedrooms
    integer bathrooms
    text notes
    text access_instructions "privado ate o aceite"
  }
  AVAILABILITIES {
    bigint user_id FK
    integer wday "0 a 6"
    time starts_at
    time ends_at
  }
  BOOKINGS {
    bigint property_id FK
    bigint cleaner_id FK
    datetime starts_at
    datetime ends_at
    integer price
    integer status
    text note
    datetime started_at
    datetime completed_at
  }
  TASKS {
    bigint booking_id FK
    string description
    boolean done
  }
  REVIEWS {
    bigint booking_id FK
    integer rating "1 a 5"
    text comment
  }
```

Fotos (propriedade e relatório) via Active Storage + Cloudinary, sem tabela própria.

**Admin master:** não tem tabela nova. É `role: admin` em `users`. Os 4 admins são criados por seed, com e-mail e senha lidos de variáveis de ambiente (`.env` local, config vars no Heroku). O cadastro público só oferece host e cleaner.

**Constraints mínimas:** foreign keys e `null: false` em tudo que é obrigatório · `ends_at > starts_at` · `rating` entre 1 e 5 · índice único em `reviews.booking_id` e em `availabilities [user_id, wday]`.

### Estados do booking

```mermaid
stateDiagram-v2
  [*] --> pending: host solicita
  pending --> accepted: cleaner aceita
  pending --> declined: cleaner recusa
  pending --> cancelled: host cancela
  accepted --> in_progress: cleaner inicia
  accepted --> cancelled: host cancela
  in_progress --> completed: checklist completo
  completed --> [*]
```

As transições vivem no model (`accept!`, `decline!`, `start!`, `complete!`, `cancel!`). `accept!` roda em transação e revalida que o cleaner não tem outro booking no horário. `complete!` falha com task pendente.

## 5. Rotas (para o ticket do TA)

```ruby
devise_for :users
root "pages#home"

namespace :host do
  root "dashboard#show"                              # host-1-overview
  resources :properties do
    resources :bookings, only: %i[new create]        # host-2 comparar / host-4 solicitar
    resource :recommendation, only: :show            # card "Sabai recomenda" (turbo frame)
  end
  resources :cleaners, only: :show                   # host-3-cleaner-profile
  resources :bookings, only: %i[index show] do       # host-7-track-manage
    patch :cancel, on: :member
    resource :review, only: %i[new create]
  end
end

namespace :cleaner do
  root "dashboard#show"                              # cleaner-1-overview
  resource :profile, only: %i[edit update]           # cleaner-2-availability
  resources :availabilities, only: %i[create update destroy]
  resources :bookings, only: %i[index show] do       # cleaner-3 pedidos / cleaner-4 detalhes
    member do
      patch :accept
      patch :decline
      patch :start                                   # cleaner-5-clean-in-progress
      patch :complete                                # cleaner-6-job-complete
    end
    resources :tasks, only: :update
  end
end

namespace :admin do                                  # só role admin
  root "dashboard#show"                              # DEV 01: totais da plataforma
  resources :hosts, only: %i[index show]             # DEV 02
  resources :properties, only: :index                # DEV 02
  resources :cleaners, only: %i[index show update]   # DEV 03: ativar e desativar
  resources :bookings, only: %i[index show]          # DEV 04: só leitura
end
```

O DEV 01 escreve este arquivo inteiro no D1–D2 (as rotas de admin no `ADM-01`). Depois disso ninguém mais precisa mexer em `routes.rb`.

## 6. Arquitetura e guardrails

- **Monolito Rails MVC**, três namespaces (`Host::`, `Cleaner::`, `Admin::`), um banco. Sem microsserviço, sem fila.
- **Controller fino:** busca, autoriza (Pundit), chama um método do model, redireciona. Regra de negócio fica no model `Booking`.
- **Um único service:** `CleanerRecommender`, porque fala com API externa.
- **Autorização:** todo controller com `authorize` ou `policy_scope`. Host só vê o que é dele; cleaner só vê bookings em que é o cleaner.
- **Admin:** `Admin::BaseController` barra quem não é admin; todo controller de admin herda dele. Admin consulta tudo, mas não muda status de booking.
- **Dado privado:** endereço completo e `access_instructions` só aparecem para o cleaner depois de `accepted`.

### IA em cinco regras

1. O Rails escolhe os candidatos (`User.available_for`). O LLM só ordena e explica.
2. O LLM devolve `{ "cleaner_id": 12, "reason": "..." }`. Preço e horário vêm do banco, nunca do LLM.
3. O Rails confere que o `cleaner_id` está na lista de candidatos. Se não estiver, descarta.
4. A IA nunca cria booking. Quem cria é o clique do host.
5. Timeout, erro ou falta de chave: mostra o cleaner mais bem avaliado, sem quebrar a página. No prompt não entra endereço, código de acesso nem dado de hóspede.

## 7. Time: um dono por card, uma raia por dev

Os quatro devs são também os quatro admins master da plataforma.

| Dev | Papel | Entrega | Raia (só este dev altera) |
|---|---|---|---|
| DEV 01 | Foundation & Deploy | Setup, schema, roles, Pundit, seeds, Heroku, base e visão geral do admin, painel | `db/`, `config/` (inclui `routes.rb`), `app/models/user.rb`, `app/policies/`, `app/controllers/admin/` (base e dashboard), `.github/`, `docs/` |
| DEV 02 | Host | Layout, propriedades, comparar e solicitar, dashboard, acompanhar, review, admin de hosts | `app/controllers/host/`, `app/views/host/`, `app/views/layouts/`, `property.rb`, `review.rb`, `Admin::HostsController` e `Admin::PropertiesController` |
| DEV 03 | Cleaner | Componentes, perfil e disponibilidade, pedidos, checklist, fotos, admin de cleaners | `app/controllers/cleaner/`, `app/views/cleaner/`, `app/views/shared/`, `availability.rb`, `Admin::CleanersController` |
| DEV 04 | Booking & IA | Model Booking, cleaners elegíveis, tasks, recomendação e fallback, admin de bookings | `booking.rb`, `task.rb`, `app/services/`, `test/models/`, `Admin::BookingsController` |

Regras para ninguém atravessar o trabalho do outro:

1. **Cada card tem um dono só**, que inicia (cria a branch) e finaliza (merge do PR). São 33 cards: 9, 9, 8 e 7.
2. **Um card em andamento por dev.** Termine antes de iniciar o próximo. O painel avisa quando alguém tem dois.
3. **Precisa de algo na raia de outro dev?** Peça no Slack ou abra uma issue para o dono. Quem altera é o dono.
4. **Review não é interferência:** todo PR tem 1 review de outro dev, que comenta e aprova, mas não commita na branch alheia. O painel marca "Outro dev no card" quando isso acontece.
5. **Contratos entre raias** são métodos públicos, combinados no D1–D2: `User.available_for(starts_at, ends_at)`, `booking.accept!`, `decline!`, `start!`, `complete!`, `cancel!`, `CleanerRecommender#call`.

Dependência crítica: DEV 02 e DEV 03 dependem do `Booking` do DEV 04. Por isso `BOOK-01` começa no D2 e o par DEV 01 + DEV 04 fecha o schema no D1. As telas de admin dos DEV 02, 03 e 04 dependem do `ADM-01` (D3–D4).

## 8. Agenda

| Dias | Fase | Gate (o que precisa estar verdadeiro no fim) |
|---|---|---|
| D1–D2 · 07–08/12 | Foundation | Todos rodam o app, logam como host e cleaner, master no Heroku com seeds |
| D3–D5 · 09–11/12 | Vertical slice | Em produção: host cadastra propriedade e solicita; cleaner vê e aceita |
| D6–D8 · 14–16/12 | Features | Checklist, conclusão, review, IA e dashboards com dados reais |
| D9 · 17/12 | QA e freeze | Teste cruzado; code freeze às 15:00 |
| D10 · 18/12 | Demo | Demo ao vivo em produção |

Se atrasar, corte nesta ordem: telas de admin (ficam só o acesso e os 4 admins), fotos, review, dashboards bonitos, IA (o fallback já entrega a tela). Nunca corte autorização nem o fluxo solicitar → aceitar → concluir.

**Rotina:** 09:00 standup de 10 min olhando o painel · 12:30 janela de merge · 17:30 merge, deploy e alguém percorre o fluxo em produção.

O backlog completo (33 cards, cada um com um dono, dias e critérios de aceite) está em `docs/dashboard/plan.json` e vira issues do GitHub com um comando (seção 11).

## 9. Day 01: checklist

**1. Produto (manhã, todos).** Cada item validado vira um ticket para o TA.
- [ ] Rever o Figma e a jornada principal de ponta a ponta
- [ ] Fechar o escopo do MVP (seção 2)
- [ ] User stories priorizadas → ticket TA (seção 3)
- [ ] DB schema no [Kitt](https://kitt.lewagon.com/db) → ticket TA (seção 4)
- [ ] Rotas e telas → ticket TA (seção 5)

**2. Setup (antes do almoço, DEV 01 dirige, os outros acompanham).**
- [ ] `rails new` com o template Devise do Le Wagon
- [ ] Repo público no GitHub, colaboradores adicionados, master protegida (1 review)
- [ ] App no Heroku com Postgres, colaboradores e primeiro deploy
- [ ] Deploy automático da master ligado; `Procfile` com `release: bin/rails db:migrate`
- [ ] Todos clonaram e rodam o app localmente
- [ ] Chaves (`.env`) fora do git e cadastradas no Heroku

**3. Core em pares (tarde).**
- [ ] Par A (DEV 01 + DEV 04): migrations, models, associações e validações
- [ ] Par A: seeds de host, cleaner, propriedades e bookings; conferir no console
- [ ] Par B (DEV 02 + DEV 03): layout, tokens Sabai e homes de host e cleaner
- [ ] Rotas e controllers base na master
- [ ] Merge, deploy e seeds rodando em produção

**4. Gestão (fim do dia, todos).**
- [ ] Backlog criado e board do GitHub Projects montado
- [ ] Usernames em `plan.json`, secret `DASHBOARD_USERS` criado e painel publicado
- [ ] `AGENTS.md` e convenções revisados por todos
- [ ] Canal do time no Slack e domínio (opcional)
- [ ] URLs (GitHub, Heroku, Figma, painel) na product page do Kitt
- [ ] Cada dev sai com a issue de amanhã atribuída

Comandos do setup (confirme o do template na aula do Le Wagon):

```bash
rails new sabai -d postgresql -m https://raw.githubusercontent.com/lewagon/rails-templates/master/devise.rb
cd sabai && gh repo create sabai --public --source=. --push
heroku create sabai-app --region us && git push heroku HEAD:master
heroku run rails db:migrate db:seed
```

## 10. Git

- Branch: `feature/HOST-01-properties` (o código da issue no nome liga a branch ao painel).
- Commit: `feat:`, `fix:`, `chore:`, em inglês, curto.
- PR: `Closes #n` na descrição, screenshot se tiver tela, 1 review de outro dev, squash merge, apagar a branch.
- Antes de cada branch nova: `git switch master && git pull && bin/rails db:migrate`.
- **Migrations:** avise no Slack antes de criar; uma pessoa por vez; nunca edite uma migration já mergeada; nunca edite `schema.rb` à mão.
- Ninguém faz push direto na master.

## 11. Painel do projeto (GitHub Pages, com login)

Página em `docs/dashboard/` com login e senha por dev. Depois de entrar, cada um vê **Meus cards** (o que é seu, quando iniciou e quando finalizou) e o painel completo: evolução em gráfico de barras contra o plano, agenda, board, time com as raias e atividade. Um workflow regera tudo a cada push, issue, PR e review, e de 30 em 30 minutos. Ninguém atualiza nada à mão:

| No Git | No painel |
|---|---|
| Issue aberta | A fazer |
| Existe branch com o código do card | Em andamento, com data de início |
| PR aberto que cita a issue | Em review |
| Issue fechada (merge com `Closes #n`) | Concluída, com data de fim |
| Label `blocked` | Selo "Bloqueada" |
| Passou do dia planejado | Selo "Atrasada" |
| Branch ou PR de quem não é o dono | Selo "Outro dev no card" |

### Como o login funciona, e o limite dele

O GitHub Pages só serve arquivos; não existe servidor para conferir senha. Por isso o build **cifra** o plano e os dados (AES-GCM) e a senha de cada dev é o que abre a cifra no navegador (PBKDF2, 600 mil iterações). Quem não tem senha baixa um arquivo ilegível.

- O login é o usuário do GitHub de cada dev; a senha tem 12 caracteres ou mais e é só do painel.
- Os acessos ficam no secret `DASHBOARD_USERS` do repositório, uma linha `login:senha` por dev. Nunca em arquivo versionado.
- Para trocar ou remover um acesso: edite o secret e rode o workflow **Dashboard** de novo.
- Sem o secret o workflow só avisa e não publica nada: o painel nunca vai ao ar aberto.
- **Limite:** o login protege a página do painel. Se o repositório for público, as issues, PRs e commits continuam visíveis no próprio GitHub. Para esconder também isso, o repositório precisa ser privado, e o Pages em repo privado exige plano pago do GitHub.

### Para ligar (uma vez, no D1)

1. Copie `docs/`, `.github/workflows/dashboard.yml` e `AGENTS.md` para o repo e adicione `_site/` ao `.gitignore`.
2. Preencha `name` e `github` de cada dev em `docs/dashboard/plan.json`.
3. Cada dev escolhe a própria senha. Em Settings › Secrets and variables › Actions, crie `DASHBOARD_USERS`:
   ```text
   usuario-do-dev-1:senha-do-dev-1
   usuario-do-dev-2:senha-do-dev-2
   usuario-do-dev-3:senha-do-dev-3
   usuario-do-dev-4:senha-do-dev-4
   ```
4. Simule e depois crie o backlog:
   ```bash
   node docs/dashboard/seed.mjs
   node docs/dashboard/seed.mjs --apply
   ```
5. Faça o merge na master. O workflow **Dashboard** roda e cria a branch `gh-pages`.
6. Settings › Pages › Deploy from a branch › `gh-pages` › `/ (root)`.
7. Se o passo de publicar falhar por permissão: Settings › Actions › General › Workflow permissions › Read and write.

Ver localmente, sem login, antes de publicar:

```bash
GITHUB_TOKEN=$(gh auth token) node docs/dashboard/build.mjs dono/sabai --open
python3 -m http.server 4173 --directory _site
```

O GitHub Projects continua valendo como board para arrastar e priorizar; o painel é a visão de leitura do standup.

## 12. Riscos

| Risco | Resposta |
|---|---|
| Conflito de `schema.rb` | Regra de migrations da seção 10; schema fechado no D1 |
| DEV 02/03 travados esperando o Booking | `BOOK-01` no D2; seeds com bookings em todos os status desde o D1 |
| API de IA fora do ar na demo | Fallback da regra 5; vídeo gravado como plano B |
| Pages não publica | O repo precisa ser público no plano gratuito do GitHub |
| Senha fraca do painel | O arquivo cifrado é público: senha curta pode ser quebrada por tentativa. Mínimo de 12 caracteres, uma por dev |
| Admin vira um sexto do escopo | Só `ADM-01` é P0; as quatro telas de admin são P1 e as primeiras a cair |
| Commits sem avatar no painel | O e-mail do `git config` precisa ser o mesmo da conta do GitHub |
