# AGENTS.md: Sabai

Instruções para agentes de IA e para o time. Rascunho inicial: revisem juntos no D1.

## Projeto

Sabai conecta hosts de aluguel por temporada a cleaners. Três perfis: host, cleaner e admin master (os quatro devs). Rails MVC monolítico, PostgreSQL, Devise, Pundit, ERB, Bootstrap/SCSS, Stimulus e Turbo. Deploy no Heroku a cada merge na master. Plano completo em `docs/PLAN.md`.

## Regras

1. **Um card por vez, do início ao fim.** O dono do card cria a branch `feature/CODIGO-descricao` (ex.: `feature/HOST-01-properties`) e fecha com PR `Closes #n`. Não inicie outro card com um em andamento.
2. **Fique na sua raia.** Só altere os arquivos do dono do card (tabela abaixo). Precisa de mudança na raia de outro dev? Pare e peça ao dono; não edite.
3. **Não faça push na master.** Todo código entra por PR com 1 review.
4. **Controller fino.** Buscar, autorizar, chamar o model, redirecionar. Regra de negócio no model.
5. **Status do booking só muda pelos métodos do model:** `accept!`, `decline!`, `start!`, `complete!`, `cancel!`. Nunca `update(status: ...)` em controller ou view.
6. **Todo controller autoriza.** `authorize` ou `policy_scope` em cada action. Nunca `Property.find(params[:id])` sem escopo do usuário.
7. **Migrations:** avise o time antes; nunca edite uma migration já mergeada nem o `schema.rb` à mão.
8. **Segredos:** nada de chave em código, seed ou commit. Use `.env` (local) e config vars (Heroku).
9. **IA:** o LLM só recebe cleaners já filtrados pelo Rails e devolve `cleaner_id` e `reason`. O Rails valida o ID. A IA nunca cria nem altera registros. Sem endereço, código de acesso ou dado de hóspede no prompt. Sempre com fallback.
10. **Dado privado:** endereço completo e instruções de acesso só para o cleaner com booking `accepted` ou adiante.
11. **Admin:** todo controller em `app/controllers/admin/` herda de `Admin::BaseController`, que barra quem não é admin. Admins nascem só por seed, com credenciais em variáveis de ambiente. O cadastro público nunca oferece o role admin.
12. **Fora do escopo:** pagamentos reais, mensagens, notificações, mapa, auto-cleaning. Não implemente sem combinar com o time.

## Raias

| Dono | Arquivos |
|---|---|
| DEV 01 | `db/`, `config/` (inclui `routes.rb`), `app/models/user.rb`, `app/policies/`, `app/controllers/admin/base_controller.rb` e `dashboard_controller.rb`, `app/views/admin/dashboard/`, `.github/`, `docs/` |
| DEV 02 | `app/controllers/host/`, `app/views/host/`, `app/views/layouts/`, `app/models/property.rb`, `app/models/review.rb`, admin de hosts e propriedades |
| DEV 03 | `app/controllers/cleaner/`, `app/views/cleaner/`, `app/views/shared/`, `app/models/availability.rb`, admin de cleaners |
| DEV 04 | `app/models/booking.rb`, `app/models/task.rb`, `app/services/`, `test/models/`, admin de bookings |

Quem é DEV 01 a 04 está em `docs/dashboard/plan.json`. Em dúvida sobre de quem é um arquivo, pergunte antes de editar.

## Antes de abrir o PR

- `bin/rails test` passa.
- Testou no navegador como host **e** como cleaner.
- Sem `binding.pry`, `console.log` ou código comentado.
- Screenshot no PR se mudou tela.

## Comandos

```bash
bin/setup                 # primeira vez
bin/dev                   # ou: rails s
bin/rails db:migrate
bin/rails db:seed         # repetível: pode rodar de novo
bin/rails test
```
