# Sabai: plano do projeto final

**Kickoff:** seg 07/12/2026 · **Demo:** sex 18/12/2026 · **10 dias úteis** · 3 devs · Rails MVC

> Uma frase: o host solicita uma limpeza para um checkout, o Sabai recomenda um cleaner, o cleaner aceita, executa o checklist e o host avalia. O perfil admin master acompanha a operação em `/admin`.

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
| Acompanhamento | GitHub Projects e painel de leitura | Ver seção 11 |

O que **não** foi cortado: Pundit, regras do booking no servidor, aprovação humana antes de qualquer contratação, fallback quando a IA falha, dados privados ocultos antes do aceite.

## 2. Escopo

**Dentro (P0):** cadastro com role · admin master (acesso restrito) · propriedades · perfil e disponibilidade do cleaner · comparar cleaners disponíveis · solicitar limpeza · aceitar/recusar · checklist e conclusão · recomendação por IA com fallback · dashboards de host e cleaner.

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

**Admin master:** não tem tabela nova. É `role: admin` em `users`. As contas administrativas são criadas por seed, com e-mail e senha lidos de variáveis de ambiente (`.env` local, config vars no Heroku). O cadastro público só oferece host e cleaner.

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
  resources :bookings, only: %i[index show]          # só leitura
end
```

O DEV 01 escreve este arquivo inteiro no D1–D2 (as rotas de admin no `ADM-01`). Depois disso ninguém mais precisa mexer em `routes.rb`.

## 6. Arquitetura

O MVP usa um monolito Rails MVC com um banco, nos namespaces `Host::`, `Cleaner::` e `Admin::`. A integração de IA roda no service síncrono `CleanerRecommender`. O contrato de elegibilidade entre booking e recomendação é `User.available_for(starts_at, ends_at)`.

Consulte o [manual dos agentes](../AGENTS.md#arquitetura-segurança-e-privacidade) para as regras de implementação e a [especificação](PRODUCT.md) para as permissões e a jornada do produto.

## 7. Dependências da entrega

As raias estão no [manual dos agentes](../AGENTS.md). Consulte o [Kanban](https://github.com/users/Luan-prog-alt/projects/1) para responsáveis, prioridades e status dos cards.

- CORE-02 (schema e models) e CORE-03 (roles e Pundit) precedem os fluxos de host e cleaner.
- BOOK-01 precede HOST-02 e CLN-02. BOOK-02 precede HOST-02 e AI-01. BOOK-03 precede a finalização de CLN-04.
- ADM-01 libera as telas de administração. UI-01 e UI-02 compartilham os contratos de tokens e componentes.
- CORE-06 incorpora à CI as verificações de `bin/ci`. A validação dos fluxos e o QA cruzado entre host e cleaner fazem parte da entrega.

## 8. Agenda

| Dias | Fase | Gate (o que precisa estar verdadeiro no fim) |
|---|---|---|
| D1–D2 · 07–08/12 | Foundation | Todos rodam o app, logam como host e cleaner, master no Heroku com seeds |
| D3–D5 · 09–11/12 | Vertical slice | Em produção: host cadastra propriedade e solicita; cleaner vê e aceita |
| D6–D8 · 14–16/12 | Features | Checklist, conclusão, review, IA e dashboards com dados reais |
| D9 · 17/12 | QA e freeze | Teste cruzado; code freeze às 15:00 |
| D10 · 18/12 | Demo | Demo ao vivo em produção |

Se atrasar, corte nesta ordem: telas de admin (fica o acesso restrito), fotos, review, dashboards bonitos, IA (o fallback já entrega a tela). Nunca corte autorização nem o fluxo solicitar → aceitar → concluir.

**Rotina:** 09:00 standup de 10 min olhando o painel · 12:30 janela de merge · 17:30 merge, deploy e alguém percorre o fluxo em produção.

O plano do painel registra 34 cards, incluindo CORE-06, com datas e critérios planejados. As issues existentes têm os critérios vigentes.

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
- [ ] Deploy automático da master ligado e `Procfile` com `release: bin/rails db:migrate`
- [ ] Todos clonaram e rodam o app localmente
- [ ] Chaves (`.env`) fora do git e cadastradas no Heroku

**3. Core e interface (tarde).**
- [ ] DEV 01: migrations, models, associações e validações
- [ ] DEV 01: seeds de host, cleaner, propriedades e bookings; conferir no console
- [ ] DEV 02 + DEV 03: layout, tokens Sabai e homes de host e cleaner
- [ ] Rotas e controllers base na master
- [ ] Merge, deploy e seeds rodando em produção

**4. Gestão (fim do dia, todos).**
- [ ] Backlog criado e board do GitHub Projects montado
- [ ] Usernames em `plan.json`, secret `DASHBOARD_USERS` criado e painel publicado
- [ ] `AGENTS.md` e convenções revisados por todos
- [ ] Canal do time no Slack e domínio (opcional)
- [ ] URLs (GitHub, Heroku, Figma, painel) na product page do Kitt
- [ ] Cada dev sai com a issue de amanhã atribuída

## 10. Fluxo de desenvolvimento

Consulte o [guia de entrada](../COMECE-AQUI.md) para o ambiente existente e o [manual dos agentes](../AGENTS.md) para convenções de branch, autorização de operações e validação de PRs.

## 11. Painel do projeto (GitHub Pages, com login)

Página em `docs/dashboard/` com login e senha por dev. Depois de entrar, cada um vê **Meus cards** (o que é seu, quando iniciou e quando finalizou) e o painel completo: evolução em gráfico de barras contra o plano, agenda, board, time com as raias e atividade. Um workflow regera tudo a cada push, issue, PR e review, e de 30 em 30 minutos. O painel apresenta os estados inferidos abaixo. Para o status oficial, consulte o campo Status do GitHub Projects.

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

Ver localmente, sem login, antes de publicar:

```bash
GITHUB_TOKEN=$(gh auth token) node docs/dashboard/build.mjs dono/sabai --open
python3 -m http.server 4173 --directory _site
```

`docs/dashboard/plan.json` fornece datas, critérios planejados e metadados ao painel. O GitHub Projects é a fonte oficial de responsáveis, prioridades e status.

## 12. Riscos

| Risco | Resposta |
|---|---|
| Conflito de `schema.rb` | Regra de migrations da seção 10; schema fechado no D1 |
| DEV 02/03 travados esperando o Booking | `BOOK-01` no D2; seeds com bookings em todos os status desde o D1 |
| API de IA fora do ar na demo | Fallback da recomendação e vídeo gravado como plano B |
| Pages não publica | O repo precisa ser público no plano gratuito do GitHub |
| Senha fraca do painel | O arquivo cifrado é público: senha curta pode ser quebrada por tentativa. Mínimo de 12 caracteres, uma por dev |
| Admin vira um sexto do escopo | Só `ADM-01` é P0; as quatro telas de admin são P1 e as primeiras a cair |
| Commits sem avatar no painel | O e-mail do `git config` precisa ser o mesmo da conta do GitHub |
