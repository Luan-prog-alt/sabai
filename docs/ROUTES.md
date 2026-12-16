# Rotas do Sabai

Mapa das rotas da aplicação por área, com quem acessa e como a autorização é feita.
A fonte de verdade é o `config/routes.rb`. O teste `test/integration/routes_doc_test.rb` só
avisa, nunca reprova: quando uma rota não aparece aqui, ou aqui consta uma que não existe mais,
ele sai como "skipped" com a lista. Ao criar uma rota, documente-a nesta página quando puder.

Convenções:

- `PATCH` vale também para o `PUT` equivalente gerado pelo Rails.
- **Autorização** resume o portão da área. Ações protegidas usam `authorize` ou `policy_scope`
  (Pundit), com buscas no escopo do usuário. As exceções públicas são explícitas em
  `ApplicationController#skip_pundit?`: Devise, `pages`, `visitor_chats` e `home_two`.

## Públicas, sem login

Autorização: `skip_pundit?`. Nenhuma destas rotas lê dado de conta. O mapa lê apenas a
população fictícia `MapPins::PUBLIC_POPULATION` e devolve contagens por célula de ~1 km.

| Verbo | Caminho | Ação | Para quê |
|---|---|---|---|
| `GET` | `/` | `pages#home` | Landing atual |
| `PATCH` | `/locale` | `locales#update` | Alterar idioma da interface (EN/PT-BR) |
| `GET` | `/faq` | `faqs#show` | Perguntas frequentes (`authorize :faq`) |
| `GET` | `/ask` | `visitor_chats#show` | Chat público da landing |
| `POST` | `/ask` | `visitor_chats#create` | Mensagem do visitante, limitada por sessão |
| `GET` | `/ask/map` | `visitor_chats#map` | Contagens do mapa (JSON) |
| `GET` | `/home-2` | `home_two#show` | Landing paralela (Mapbox 3D, tour guiado) |
| `POST` | `/home-2/chat` | `home_two#chat` | Chat da home-2, limite de 10 mensagens |
| `GET` | `/home-2/map` | `home_two#map` | Contagens do mapa da home-2 (JSON) |

## Conta (Devise)

Autorização: Devise. Cadastro público oferece só host e cleaner; contas de admin vêm do seed.
E-mail, senha e exclusão da conta ficam só com o dono, inclusive durante o "entrar como".

| Verbo | Caminho | Ação | Para quê |
|---|---|---|---|
| `GET` | `/users/sign_in` | `devise/sessions#new` | Tela de login |
| `POST` | `/users/sign_in` | `devise/sessions#create` | Login |
| `DELETE` | `/users/sign_out` | `devise/sessions#destroy` | Logout |
| `GET` | `/users/password/new` | `devise/passwords#new` | Pedir redefinição de senha |
| `POST` | `/users/password` | `devise/passwords#create` | Enviar instruções de redefinição |
| `GET` | `/users/password/edit` | `devise/passwords#edit` | Tela de nova senha |
| `PATCH` | `/users/password` | `devise/passwords#update` | Gravar nova senha |
| `GET` | `/users/sign_up` | `users/registrations#new` | Cadastro unificado com escolha entre host e cleaner |
| `POST` | `/users` | `users/registrations#create` | Criar conta |
| `GET` | `/users/edit` | `users/registrations#edit` | Editar conta |
| `PATCH` | `/users` | `users/registrations#update` | Gravar conta |
| `DELETE` | `/users` | `users/registrations#destroy` | Excluir conta |
| `GET` | `/users/cancel` | `users/registrations#cancel` | Cancelar cadastro em andamento |

## Host e cleaner

Autorização: login + Pundit. Cada pessoa vê só os próprios registros (`policy_scope`).

| Verbo | Caminho | Ação | Para quê |
|---|---|---|---|
| `GET` | `/assistant` | `assistants#show` | Assistente flutuante |
| `POST` | `/assistant` | `assistants#create` | Pergunta ao assistente (sem dado da conta no LLM) |
| `GET` | `/search` | `searches#show` | Busca dentro da conta |
| `GET` | `/notifications` | `notifications#index` | Notificações |
| `PATCH` | `/notifications/:id/read` | `notifications#read` | Marcar uma como lida |
| `PATCH` | `/notifications/read_all` | `notifications#read_all` | Marcar todas como lidas |
| `GET` | `/support_tickets` | `support_tickets#index` | Meus chamados |
| `GET` | `/support_tickets/new` | `support_tickets#new` | Novo chamado |
| `POST` | `/support_tickets` | `support_tickets#create` | Abrir chamado |
| `GET` | `/support_tickets/:id` | `support_tickets#show` | Ver chamado |
| `POST` | `/support_tickets/:id/reply` | `support_tickets#reply` | Responder chamado |
| `PATCH` | `/support_tickets/:id/close` | `support_tickets#close` | Encerrar chamado |
| `POST` | `/bookings/:booking_id/messages` | `booking_messages#create` | Mensagem dentro de uma limpeza |
| `DELETE` | `/impersonation` | `impersonations#destroy` | Sair do "entrar como" e voltar ao admin |

## Host (`/host`)

Autorização: `require_role!(:host)` + Pundit no escopo do host.

| Verbo | Caminho | Ação | Para quê |
|---|---|---|---|
| `GET` | `/host/profile/edit` | `host/profiles#edit` | Meu perfil (contato, endereço e documentos) |
| `PATCH` | `/host/profile` | `host/profiles#update` | Gravar perfil |
| `GET` | `/host/properties` | `host/properties#index` | Meus imóveis |
| `GET` | `/host/properties/new` | `host/properties#new` | Novo imóvel |
| `POST` | `/host/properties` | `host/properties#create` | Cadastrar imóvel |
| `GET` | `/host/properties/:id/edit` | `host/properties#edit` | Editar imóvel |
| `PATCH` | `/host/properties/:id` | `host/properties#update` | Gravar imóvel |
| `DELETE` | `/host/properties/:id` | `host/properties#destroy` | Apagar imóvel |
| `POST` | `/host/properties/location_preview` | `host/properties#location_preview` | Prévia do endereço no cadastro |
| `POST` | `/host/properties/:id/location_preview` | `host/properties#location_preview` | Prévia do endereço na edição |
| `GET` | `/host/properties/:property_id/recommendation` | `host/recommendations#show` | Cleaner recomendado (LLM com fallback) |
| `GET` | `/host/properties/:property_id/bookings/new` | `host/bookings#new` | Pedir limpeza |
| `GET` | `/host/properties/:property_id/bookings/availability` | `host/bookings#availability` | Cleaners livres no horário |
| `POST` | `/host/properties/:property_id/bookings` | `host/bookings#create` | Criar pedido |
| `POST` | `/host/properties/:property_id/bookings/bulk` | `host/bookings#bulk` | Criar pedidos em lote |
| `GET` | `/host/bookings` | `host/bookings#index` | Minhas limpezas |
| `GET` | `/host/bookings/:id` | `host/bookings#show` | Acompanhar limpeza |
| `PATCH` | `/host/bookings/:id/cancel` | `host/bookings#cancel` | Cancelar pedido |
| `POST` | `/host/bookings/:id/review` | `host/bookings#review` | Avaliar cleaner |
| `PATCH` | `/host/bookings/:id/start_requests/:request_id/approve` | `host/cleaning_start_requests#approve` | Aprovar pedido de início |
| `PATCH` | `/host/bookings/:id/start_requests/:request_id/decline` | `host/cleaning_start_requests#decline` | Recusar pedido de início |
| `GET` | `/host/find_cleaners` | `host/bookings#find_cleaners` | Buscar cleaners |
| `GET` | `/host/calendar` | `host/calendars#show` | Calendário do host |
| `GET` | `/host/postal_code` | `host/postal_codes#show` | Consulta de CEP |
| `GET` | `/host/job_posts` | `host/job_posts#index` | Minhas vagas |
| `GET` | `/host/job_posts/new` | `host/job_posts#new` | Nova vaga |
| `POST` | `/host/job_posts` | `host/job_posts#create` | Publicar vaga |
| `GET` | `/host/job_posts/:id` | `host/job_posts#show` | Ver vaga e candidaturas |
| `GET` | `/host/job_posts/:id/checkout` | `host/job_posts#checkout` | Revisar pagamento (simulado) |
| `PATCH` | `/host/job_posts/:id/pay` | `host/job_posts#pay` | Confirmar pagamento (simulado) |
| `PATCH` | `/host/job_posts/:id/cancel` | `host/job_posts#cancel` | Cancelar vaga |
| `PATCH` | `/host/job_posts/:id/applications/:application_id/hire` | `host/job_posts#hire` | Contratar candidato |

## Cleaner (`/cleaner`)

Autorização: `require_role!(:cleaner)` + Pundit no escopo do cleaner. Endereço completo e
instruções de acesso só aparecem para o cleaner designado a partir do aceite.
O status do booking muda só pelos métodos do model (`accept!`, `decline!`, `start!`, `complete!`, `cancel!`).

| Verbo | Caminho | Ação | Para quê |
|---|---|---|---|
| `GET` | `/cleaner/requests` | `cleaner/bookings#requests` | Pedidos recebidos |
| `GET` | `/cleaner/bookings` | `cleaner/bookings#index` | Minhas limpezas |
| `GET` | `/cleaner/bookings/:id` | `cleaner/bookings#show` | Detalhe da limpeza |
| `PATCH` | `/cleaner/bookings/:id/accept` | `cleaner/bookings#accept` | Aceitar |
| `PATCH` | `/cleaner/bookings/:id/decline` | `cleaner/bookings#decline` | Recusar |
| `PATCH` | `/cleaner/bookings/:id/start` | `cleaner/bookings#start` | Iniciar |
| `PATCH` | `/cleaner/bookings/:id/complete` | `cleaner/bookings#complete` | Concluir (exige checklist) |
| `PATCH` | `/cleaner/bookings/:id/cancel` | `cleaner/bookings#cancel` | Cancelar |
| `PATCH` | `/cleaner/bookings/:id/tasks/:task_id` | `cleaner/bookings#complete_task` | Marcar item do checklist |
| `GET` | `/cleaner/bookings/:id/confirmation` | `cleaner/confirmations#show` | Comprovante da limpeza |
| `GET` | `/cleaner/jobs` | `cleaner/jobs#index` | Vagas abertas |
| `GET` | `/cleaner/jobs/:id` | `cleaner/jobs#show` | Detalhe da vaga (fotos, tamanho, checklist; sem endereço) |
| `POST` | `/cleaner/jobs/:id/apply` | `cleaner/jobs#apply` | Candidatar-se |
| `PATCH` | `/cleaner/jobs/:id/withdraw` | `cleaner/jobs#withdraw` | Retirar candidatura |
| `GET` | `/cleaner/schedule` | `cleaner/schedules#show` | Agenda |
| `GET` | `/cleaner/job_history` | `cleaner/job_histories#show` | Histórico |
| `GET` | `/cleaner/availability/edit` | `cleaner/availabilities#edit` | Disponibilidade |
| `PATCH` | `/cleaner/availability` | `cleaner/availabilities#update` | Gravar disponibilidade |
| `GET` | `/cleaner/profile` | `cleaner/profiles#show` | Ver perfil |
| `GET` | `/cleaner/profile/edit` | `cleaner/profiles#edit` | Perfil |
| `PATCH` | `/cleaner/profile` | `cleaner/profiles#update` | Gravar perfil |
| `GET` | `/cleaner/plan/edit` | `cleaner/plans#edit` | Plano |
| `PATCH` | `/cleaner/plan` | `cleaner/plans#update` | Gravar plano |

## Admin (`/admin`)

Autorização: herança de `Admin::BaseController` (`require_admin`) + Pundit. O admin consulta
bookings sem mudar o status deles. As únicas escritas do admin são as listadas como tal abaixo.

| Verbo | Caminho | Ação | Para quê |
|---|---|---|---|
| `GET` | `/admin` | `admin/dashboard#show` | Visão geral da plataforma |
| `GET` | `/admin/bookings` | `admin/bookings#index` | Todas as limpezas (leitura) |
| `GET` | `/admin/bookings/:id` | `admin/bookings#show` | Detalhe da limpeza (leitura) |
| `GET` | `/admin/hosts` | `admin/hosts#index` | Hosts (leitura) |
| `GET` | `/admin/properties` | `admin/properties#index` | Imóveis (leitura) |
| `GET` | `/admin/cleaners` | `admin/cleaners#index` | Cleaners |
| `PATCH` | `/admin/cleaners/:id` | `admin/cleaners#update` | **Escrita:** ativar ou desativar um cleaner |
| `GET` | `/admin/support_tickets` | `admin/support_tickets#index` | Fila de chamados |
| `GET` | `/admin/support_tickets/:id` | `admin/support_tickets#show` | Ver chamado |
| `POST` | `/admin/support_tickets/:id/reply` | `admin/support_tickets#reply` | **Escrita:** responder chamado |
| `PATCH` | `/admin/support_tickets/:id/close` | `admin/support_tickets#close` | **Escrita:** encerrar chamado |
| `GET` | `/admin/observability` | `admin/observability#show` | Observabilidade do produto (só contagens) |
| `GET` | `/admin/qa` | `admin/qa#show` | Painel de QA |
| `POST` | `/admin/impersonation` | `admin/impersonations#create` | **Escrita:** "entrar como" host ou cleaner, auditado em `impersonations`, expira em 30 min |

## Notas de comportamento

- **Assistente entre telas:** o painel do assistente usa `data-turbo-permanent`, então o Turbo
  mantém o mesmo elemento ao navegar pelos links do app. Ao trocar de usuário (inclusive no
  "entrar como"), `resetIfIdentityChanges` limpa a conversa, para nada de uma conta aparecer na outra.
- **"Entrar como":** troca o usuário da sessão; as policies da conta continuam valendo. Não cria
  exceção de autorização e nunca vale para a conta de outro admin.
