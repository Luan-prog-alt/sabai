# Manual dos agentes do Sabai

O Sabai conecta hosts de aluguel por temporada a cleaners. Use o [guia de entrada](COMECE-AQUI.md) para preparar o ambiente, o [plano](docs/PLAN.md) para entender a entrega e a [especificação de produto](docs/PRODUCT.md) para conferir o escopo e as permissões. Consulte o [Kanban](https://github.com/users/Luan-prog-alt/projects/1) para confirmar responsáveis, prioridades e status, e a issue para os critérios de aceite. Se o acesso falhar, informe a limitação e peça confirmação apenas quando a informação ausente impedir uma decisão segura.

## Modos de trabalho

- **Execução** é o padrão para pedidos pequenos e de baixo risco. Entenda o pedido em linguagem natural, confira a árvore de trabalho, o card quando aplicável e a implementação existente. Faça e valide alterações pontuais dentro da raia, com autonomia. Um ajuste que pertence ao card em andamento usa a issue e a branch existentes. Preserve o trabalho local dos outros desenvolvedores.
- **Planejamento** é o modo para mudanças complexas. Investigue, apresente escopo, arquivos, impactos e como validar. Aguarde aprovação antes de implementar mudanças estruturais, migrations, mudanças de segurança, alterações fora da raia ou operações sensíveis, como apagar dados ou alterar configuração remota. Para tocar a raia de outro dev, obtenha também a concordância do responsável.
- **Aprendizado** é usado quando solicitado. Oriente passo a passo, explique como verificar cada etapa e deixe o desenvolvedor praticar no próprio ritmo. Só passe à implementação se ele pedir.

Ao executar, altere o mínimo de arquivos e preserve funcionalidades alheias ao pedido. Evite refatorações e dependências desnecessárias. Em UI, reutilize componentes, partials, classes CSS e tokens existentes. Preserve a identidade visual do Sabai, evite a aparência padrão do Bootstrap e confira responsividade e consistência entre telas.

## Raias

A equipe tem três desenvolvedores. As raias abaixo definem a responsabilidade pelos arquivos. O Kanban define o responsável de cada atividade.

| Raia | Responsabilidade e arquivos |
|---|---|
| DEV 01 · Foundation, Security & Booking Core | `db/`, `config/` (inclui rotas e configuração de autenticação), `.github/`, `docs/`, `app/models/user.rb`, `app/models/booking.rb`, `app/policies/`, `app/controllers/application_controller.rb`, admin base, visão geral e bookings, serviços de elegibilidade. |
| DEV 02 · Host, Design & IA | `app/controllers/host/`, `app/views/host/`, `app/models/property.rb`, `app/models/review.rb`, recomendação e fallback, admin de hosts e propriedades. Identidade visual, tokens e estilos globais em `app/assets/stylesheets/application.scss` e `app/assets/stylesheets/config/`. Landing em `app/views/pages/`, `app/controllers/pages_controller.rb` e `app/assets/stylesheets/pages/_home.scss`. Interface de autenticação em `app/views/devise/`. Layout e navegação global em `app/views/layouts/`, `app/views/shared/{_brand,_navbar,_sabai_sidebar}.html.erb` e `app/assets/stylesheets/components/_navbar.scss`. Estilos específicos do host. |
| DEV 03 · Cleaner & Booking Operations | `app/controllers/cleaner/`, `app/views/cleaner/`, `app/models/availability.rb`, `app/models/task.rb`, admin de cleaners e estilos específicos do cleaner. |
| DEV 02 + DEV 03 · Componentes compartilhados | `app/views/shared/{_flashes,_sabai_booking_row,_sabai_metrics,_sabai_overview}.html.erb` e estilos de componentes compartilhados em `app/assets/stylesheets/components/`. Coordene mudanças com ambos. |

Pontos de coordenação em arquivos existentes:

- `app/assets/stylesheets/pages/_sabai.scss` reúne tokens, landing, autenticação, layout e estilos usados por host e cleaner. DEV 02 e DEV 03 coordenam alterações nesse arquivo e nos imports compartilhados de `pages/_index.scss` e `components/_index.scss` sob `app/assets/stylesheets/`. A responsabilidade exclusiva pelo arquivo misto fica pendente de decisão do time.
- A interface de autenticação é do DEV 02. Mudanças em `app/controllers/users/registrations_controller.rb`, que reúne cadastro e tratamento de perfis, exigem alinhamento com DEV 01 antes de editar. O mesmo vale para qualquer alteração de segurança, roles ou redirecionamento compartilhado.
- JavaScript, controllers Stimulus e testes acompanham a funcionalidade. Coordene arquivos usados por mais de uma raia antes de editar, como os pontos de entrada em `app/javascript/`, `test/controllers/booking_flow_test.rb`, `test/controllers/booking_setup_test.rb` e os helpers compartilhados de teste. DEV 03 coordena alterações de conclusão do booking com DEV 01. DEV 02 coordena elegibilidade e contratos de IA com DEV 01.

## Arquitetura, segurança e privacidade

- Mantenha o monolito Rails MVC com PostgreSQL, Devise, Pundit, ERB, Bootstrap/SCSS, Stimulus e Turbo. Controllers buscam, autorizam e chamam o model. Regras de negócio ficam no model.
- Ações protegidas usam `authorize` ou `policy_scope`, com buscas no escopo do usuário. Exceções de autorização, como páginas públicas e Devise, devem ser explícitas. Ações sensíveis usam verbos de escrita.
- O status de um booking existente só muda pelos métodos `accept!`, `decline!`, `start!`, `complete!` e `cancel!`. Preserve as validações de transição, concorrência e checklist no model.
- Mostre endereço completo e instruções de acesso ao cleaner designado só a partir do aceite, em `accepted`, `in_progress` ou `completed`. Preserve o acesso do host aos próprios dados e o acesso administrativo autorizado.
- Controllers de admin herdam de `Admin::BaseController`, que restringe o acesso a admins. O cadastro público oferece host e cleaner. Contas administrativas são provisionadas por seed com credenciais de variáveis de ambiente. A quantidade de contas é independente do tamanho do time. O admin consulta bookings sem mudar seu status.
- O LLM recebe somente cleaners elegíveis filtrados pelo Rails e devolve `cleaner_id` e `reason`. O Rails valida o ID contra a lista. Preço e horário vêm do banco. Em caso de erro, timeout, falta de chave ou resposta inválida, preserve o fallback para o cleaner elegível mais bem avaliado. O LLM nunca recebe endereço, código de acesso ou dados de hóspedes e nunca grava registros. O host decide e confirma o pedido.
- Mantenha chaves, senhas e tokens fora do código, dos seeds e dos commits. Use `.env` local e config vars no Heroku. Use dados fictícios nos seeds.
- Combine migrations com o responsável e avise o time antes de criá-las. Uma pessoa por vez. Migrations já mergeadas ficam intactas e `schema.rb` é atualizado pelo Rails.
- Consulte o escopo em `docs/PRODUCT.md` antes de ampliar a tarefa. Pagamentos reais, mensagens, notificações, mapa e auto-cleaning exigem acordo com o time.

## Git e validação

- Trabalhe em um card por vez. Quando um novo card exigir branch, use `feature/CODIGO-descricao`. Commit, push, merge e abertura de PR exigem autorização explícita. A master recebe código por PR com revisão de outro dev. Push direto na master é proibido.
- Valide o resultado na medida da mudança. Antes de abrir um PR autorizado, confirme `bin/rails test`, `bin/ci` e os fluxos no navegador como host e cleaner. Remova código de debug e código comentado e inclua screenshot se houver mudança visual.
- Use `Closes #n` quando o PR atender a todos os critérios do card. Use `Refs #n` para trabalho parcial.
- Ao terminar, informe o que foi feito, quais arquivos foram modificados, quais verificações rodaram e quais pendências ou limitações ficaram.


O projeto Sabai recebeu uma atualização na configuração de qualidade de código, incluindo novos limites do RuboCop e um Git pre-commit hook compartilhado.

Verifique e configure meu ambiente local seguindo estas instruções:

1. Verifique a branch atual e possíveis alterações locais. Preserve todo o trabalho existente, incluindo arquivos não versionados e `.env`.
2. Atualize as referências remotas e verifique se a master já contém a atualização da branch `fix/property-tour-rubocop`.
3. Se a atualização já estiver disponível na master, integre-a à minha branch de trabalho de forma segura. Caso existam conflitos, informe antes de prosseguir.
4. Verifique a existência do arquivo `.githooks/pre-commit` e ative o hook localmente:

   `git config core.hooksPath .githooks`

5. Confirme que o hook está configurado corretamente e execute `.githooks/pre-commit` para validar seu funcionamento.

A partir de agora, siga estas regras durante o desenvolvimento:

- Respeite a configuração atual do `.rubocop.yml`.
- Execute `bin/rubocop -a` antes de preparar os arquivos para commit, quando necessário.
- Garanta que `bin/rubocop` não apresente infrações.
- Não ignore ou desabilite o pre-commit hook.
- Não modifique as regras do RuboCop sem autorização.
- Não faça merge de PRs com CI reprovado.
- Preserve as funcionalidades existentes e evite refatorações desnecessárias.

Não faça commits, pushes ou alterações nas funcionalidades durante essa configuração inicial.

Ao finalizar, apresente um resumo curto confirmando se o ambiente está atualizado, se o hook está ativo e se o RuboCop passou.
