# Tipologia do Sabai

O Sabai é um **monólito Rails 8.1 com páginas renderizadas no servidor**. Ele funciona como um **marketplace de dois lados**, que liga hosts de aluguel por temporada a cleaners. Tem **três perfis com permissões diferentes** (host, cleaner e admin) e usa **IA consultiva com fallback**.

| Dimensão | Classificação | Onde aparece no código |
|---|---|---|
| **Domínio** | Marketplace de serviço: hosts contratam cleaners | `Booking`, `Property`, `Availability`, `Task`, `Review` |
| **Arquitetura** | Monólito MVC, sem API separada nem SPA | Controllers por perfil (`host/`, `cleaner/`, `admin/`), regras de negócio nos models |
| **Frontend** | Hotwire: ERB, Turbo e Stimulus, com importmap e sem build de JS | Bootstrap/SCSS com tokens próprios |
| **Acesso** | Três perfis com controle por papel | Devise (login), Pundit (`app/policies/`), `Admin::BaseController` e "entrar como" auditado |
| **Dados** | PostgreSQL com busca vetorial | gem `neighbor` (`KnowledgeChunk`, `FaqRetriever`, `EmbeddingClient`) |
| **IA** | LLM consultivo, que nunca decide nem grava | `CleanerRecommender` (o Rails valida o `cleaner_id`), `Assistant*` (classifica numa lista fechada de intenções), `Visitor*` (chat público com teto de gasto) |
| **Integrações** | Serviços externos isolados em `app/services/` | Mapbox, ViaCEP, Cloudinary, Kuula e OpenAI |
| **Infra** | Stack Solid do Rails 8: fila, cache e websockets no próprio Postgres, sem Redis | `solid_queue`, `solid_cache`, `solid_cable`; deploy no Heroku |
| **Observabilidade** | Própria, guardando só contagens e nomes de código | `app/models/observability/`, `MetricRollup`, `ErrorGroup` |
| **Organização do time** | Três raias de responsabilidade, Kanban e PR com revisão obrigatória | [`AGENTS.md`](../AGENTS.md), `.githooks/`, `bin/ci` |

## Logins

O login usa o **Devise** com e-mail e senha. Os módulos ativos ficam em `app/models/user.rb`: `database_authenticatable`, `registerable`, `recoverable`, `rememberable` e `validatable`. Não há login social, confirmação de e-mail nem bloqueio por tentativas.

| Perfil | Como a conta nasce | Para onde vai depois do login |
|---|---|---|
| **Host** | Cadastro público | `host_bookings_path` |
| **Cleaner** | Cadastro público | `cleaner_bookings_path` |
| **Admin** | Só por seed, com credenciais em variáveis de ambiente (`SABAI_ADMIN_n_EMAIL` e `SABAI_ADMIN_n_PASSWORD`) | `admin_root_path` |

- **Cadastro.** `Users::RegistrationsController` aceita apenas `host` ou `cleaner`. Como o `role` não entra pelo `permit`, ninguém consegue se cadastrar como admin. O link `?role=host` só deixa o perfil pré-selecionado, e a pessoa ainda pode trocar antes de criar a conta. Uma conta que já tem limpezas não pode ser excluída, porque os bookings guardam o histórico.
- **Redirecionamento.** `after_sign_in_path_for` devolve a página que a pessoa tentava abrir ou, se não houver, a área inicial do perfil (`role_home_path`).
- **Páginas sem login.** A landing, o chat da landing, a home-2 e as telas do Devise; elas aparecem em `skip_pundit?`. Todo o resto exige `authenticate_user!`.
- **Contas de demonstração.** São criadas pelos seeds com a senha de `SABAI_DEMO_PASSWORD`. Nenhuma credencial fica no código.
- **"Entrar como" (`/admin/qa`).** O admin troca a sessão para uma conta de host ou cleaner, e as policies dessa conta continuam valendo. Cada entrada é registrada em `impersonations`. A sessão expira em 30 minutos (`Impersonation::DURATION`), e o admin só recupera a própria sessão se for o mesmo admin, com a mesma senha de quando entrou, dentro da tolerância de `RETURN_GRACE`. Durante o teste, as telas de conta do Devise (e-mail, senha e exclusão) ficam bloqueadas. Ao sair, a sessão é encerrada sem apagar o "lembrar de mim" do dono da conta nos outros aparelhos.

## Segurança e LGPD

O dado pessoal mais sensível do Sabai são os documentos do host (RG, CPF e passaporte), pedidos no perfil para o selo de perfil verificado. A regra é guardar o mínimo, cifrar o que é identificador e deixar tudo isso fora de logs, IA e métricas.

| Dado | Onde fica | Quem vê | Proteção |
|---|---|---|---|
| Números de RG, CPF e passaporte | Postgres, colunas cifradas | Só o host dono | Active Record Encryption; chaves `ACTIVE_RECORD_ENCRYPTION_*` nas config vars do Heroku, que não podem ser trocadas nem apagadas |
| Arquivos dos documentos | Cloudinary | Só o host dono | Armazenamento autenticado com URL assinada; a tela mostra só o nome do arquivo, sem link |
| Telefone, endereço e CEP do host | Postgres | Só o host dono | Pundit (`update_host_profile?`) |
| Acesso do admin | — | Só pelo "entrar como" | Auditado em `impersonations`; e-mail, senha e exclusão ficam ocultos durante o teste |
| **Logs** | Log do Rails | Time | Contato, endereço e números de documento saem como `[FILTERED]` (`config/initializers/filter_parameter_logging.rb`) |
| **Cache** | — | — | O perfil não é cacheado: a página é montada a cada acesso, só para o dono |
| IA e observabilidade | — | Nunca recebem | Fora dos prompts e das métricas, que guardam só contagens e nomes de código |

- **"Verificado" hoje quer dizer perfil completo.** Ninguém confere os documentos.
- **Arquivo enviado é conferido pelo conteúdo** (PDF, JPEG ou PNG, até 5 MB), não pela extensão.
- **Próximos passos:** pasta própria no Cloudinary para os documentos (hoje dividem a pasta das fotos de imóvel) e, se o time quiser, um documento de LGPD completo, com base legal, retenção e exclusão.

## Princípios que definem o tipo

- **O LLM não tem autoridade.** Ele só escolhe dentro de listas que o Rails já filtrou (cleaners elegíveis, intenções fechadas, perfis host, cleaner ou desconhecido), e o Rails confere cada resposta. Sem chave ou em qualquer falha, há sempre um fallback: o cleaner elegível mais bem avaliado, ou o texto da ajuda.
- **O booking é uma máquina de estados.** O status só muda por `accept!`, `decline!`, `start!`, `complete!` e `cancel!`. Por isso dá para garantir regras como "o cleaner só vê o endereço a partir do aceite".
- **Tudo roda num processo e num banco.** Com fila, cache e cable no Postgres, a operação fica simples para um time de três pessoas.

Para escopo e permissões, consulte [PRODUCT.md](PRODUCT.md). Para a entrega, consulte [PLAN.md](PLAN.md).
