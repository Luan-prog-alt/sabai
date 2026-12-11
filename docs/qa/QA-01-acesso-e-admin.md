# QA-01: acesso e admin

Roteiro manual para rodar **em produção** antes da demo. Pergunta única: alguém consegue ver ou mexer no que não é seu?

Cobre as telas que entraram até 11/12/2026: chat da limpeza, tickets, ajuda, busca no topo e calendário do host.

## Antes de começar

**Contas** (as dos seeds; as senhas ficam nas config vars do Heroku, nunca em issue, PR ou chat):

| Papel no roteiro | Conta | Senha |
|---|---|---|
| Host A | `ana.host@sabai.test` | `SABAI_DEMO_PASSWORD` |
| Host B | `bruno.host@sabai.test` | `SABAI_DEMO_PASSWORD` |
| Cleaner 1 | `carla.cleaner@sabai.test` | `SABAI_DEMO_PASSWORD` |
| Cleaner 2 | `diego.cleaner@sabai.test` | `SABAI_DEMO_PASSWORD` |
| Admin | `SABAI_ADMIN_1_EMAIL` | `SABAI_ADMIN_1_PASSWORD` |

Abra cada conta em uma janela anônima separada, para uma sessão não contaminar a outra.

**Dados.** Os seeds já trazem a limpeza **pendente** (Copacabana Studio × Carla) e a **aceita** (Ipanema Two Bedroom × Diego, com conversa). Se ainda estiverem nesse estado, use-as. Falta criar:

1. Host B: uma vaga (Job board → nova vaga) e um ticket (Support → New ticket).
2. Host A: uma vaga, e o cleaner 1 se candidata a ela em Find jobs.

**URLs para anotar** (o número no fim é o ID):

| O quê | Onde pegar | Formato |
|---|---|---|
| Imóvel do host B | Properties → editar | `/host/properties/ID/edit` |
| Limpeza do host B | Cleanings → abrir qualquer uma | `/host/bookings/ID` |
| Vaga do host B | Job board → abrir | `/host/job_posts/ID` |
| Ticket do host B | Support → abrir | `/support_tickets/ID` |
| Limpeza pendente (host A × cleaner 1) | Cleanings do host A | `/host/bookings/ID` |
| Limpeza aceita (host A × cleaner 2) | Cleanings do host A | `/host/bookings/ID` |
| Imóvel do host A | Properties → editar | `/host/properties/ID/edit` |

O cleaner abre a mesma limpeza em `/cleaner/bookings/ID`, com o mesmo ID.

**Vocabulário dos resultados:**

- **Não encontrada**: a página 404.
- **Volta para o início**: a pessoa cai na página inicial do próprio perfil, com um aviso no topo. O texto é *You are not authorized to access this page.* ou *You are not authorized to perform this action.* Os dois valem.
- **Tela de login**: `/users/sign_in`.

## 1. Visitante (sem login)

| # | Ação | Esperado | OK? |
|---|---|---|---|
| 1.1 | Abrir `/host/bookings`, `/host/calendar`, `/host/properties`, `/host/job_posts`, `/host/postal_code?cep=01001000` | Tela de login em todas | ☐ |
| 1.2 | Abrir `/cleaner/bookings`, `/cleaner/requests`, `/cleaner/schedule`, `/cleaner/jobs`, `/cleaner/profile/edit` | Tela de login em todas | ☐ |
| 1.3 | Abrir `/admin`, `/admin/bookings`, `/admin/support_tickets` | Tela de login em todas | ☐ |
| 1.4 | Abrir `/support_tickets`, `/faq`, `/search?q=teste`, `/users/edit` | Tela de login em todas | ☐ |
| 1.5 | Colar a URL de uma limpeza e a de um ticket | Tela de login, sem mostrar nada do conteúdo | ☐ |
| 1.6 | Abrir `/`, `/users/sign_in`, `/users/sign_up` | Abrem normalmente | ☐ |
| 1.7 | Em `/users/sign_up`, conferir as opções de perfil | Só host e cleaner; admin não aparece | ☐ |

## 2. Host A não alcança o host B

Logado como host A. `ID_B` é o ID do imóvel do host B; `ID_A`, o do imóvel do host A.

| # | Ação | Esperado | OK? |
|---|---|---|---|
| 2.1 | Colar a URL de edição do imóvel do host B | Não encontrada | ☐ |
| 2.2 | Abrir `/host/properties/ID_B/bookings/new` | Não encontrada | ☐ |
| 2.3 | Colar a URL da limpeza do host B | Não encontrada | ☐ |
| 2.4 | Colar a URL da vaga do host B | Não encontrada | ☐ |
| 2.5 | Colar a URL do ticket do host B | Não encontrada | ☐ |
| 2.6 | Olhar Properties, Cleanings, Job board, Calendar e Support | Só itens do host A; nenhum nome de imóvel do host B | ☐ |
| 2.7 | Abrir `/host/calendar?property_id=ID_B` e `/host/calendar?property_ids[]=ID_B` | Não encontrada nas duas | ☐ |
| 2.8 | Abrir `/host/bookings?calendar_property_id=ID_B` | Não encontrada | ☐ |
| 2.9 | Abrir `/host/properties/ID_A/bookings/new?search_property_id=ID_B` | Não encontrada | ☐ |
| 2.10 | Abrir `/host/job_posts/new?property_id=ID_B` | O formulário abre, mas a lista só tem imóveis do host A | ☐ |

## 3. Cada perfil no seu lugar

| # | Quem | Ação | Esperado | OK? |
|---|---|---|---|---|
| 3.1 | Host A | Abrir `/admin`, `/admin/bookings`, `/admin/support_tickets` | Volta para o início | ☐ |
| 3.2 | Cleaner 1 | As mesmas três URLs | Volta para o início | ☐ |
| 3.3 | Host A | Abrir `/cleaner/bookings`, `/cleaner/requests`, `/cleaner/jobs`, `/cleaner/schedule` | Volta para o início | ☐ |
| 3.4 | Cleaner 1 | Abrir `/host/bookings`, `/host/properties`, `/host/calendar`, `/host/find_cleaners`, `/host/job_posts`, `/host/postal_code?cep=01001000` | Volta para o início | ☐ |
| 3.5 | Admin | Abrir `/admin`, `/admin/bookings`, uma limpeza, `/admin/support_tickets`, um ticket | Abrem | ☐ |
| 3.6 | Admin | Abrir `/host/bookings`, `/cleaner/bookings`, `/support_tickets`, `/faq`, `/search?q=teste` | Volta para o início | ☐ |
| 3.7 | Admin | Olhar o topo da tela | Sem caixa de busca | ☐ |

## 4. Endereço e acesso só depois do aceite

Atenção: a Carla também tem uma limpeza em andamento no Ipanema Two Bedroom. Nessa ela vê o endereço, e está certo. Os passos abaixo falam da **pendente** (Copacabana Studio).

| # | Quem | Ação | Esperado | OK? |
|---|---|---|---|---|
| 4.1 | Cleaner 1 | Abrir a limpeza pendente (`/cleaner/bookings/ID`) | Nome do imóvel, bairro e preço. Em Address aparece *Available after accepting the booking.* **Sem** rua, número e instruções de acesso. O mapa, se carregar, mostra só a região do bairro | ☐ |
| 4.2 | Cleaner 1 | Na mesma página, ver o código-fonte (Ctrl+U) e procurar o nome da rua | Não aparece | ☐ |
| 4.3 | Cleaner 1 | Olhar Overview, Requests e My Schedule | Em Overview e Requests a pendente aparece sem endereço. Em My Schedule ela não aparece | ☐ |
| 4.4 | Cleaner 1 | Abrir `/cleaner/bookings/ID/confirmation` da pendente | Não encontrada | ☐ |
| 4.5 | Cleaner 1 | Abrir `/cleaner/bookings/ID.json` da pendente | `{}` ou um JSON com `"precision":"approximate_..."`. **Nunca** `"precision":"exact"` | ☐ |
| 4.6 | Cleaner 2 | Abrir a limpeza aceita e, em My Schedule, View confirmation | Endereço completo e instruções de acesso aparecem nas duas | ☐ |
| 4.7 | Cleaner 1 | Abrir `/cleaner/bookings/ID`, `/cleaner/bookings/ID/confirmation` e `/cleaner/bookings/ID.json` com o ID da limpeza aceita do cleaner 2 | Não encontrada nas três | ☐ |
| 4.8 | Cleaner 1 | Abrir Find jobs e a vaga do host B; ver também o código-fonte | Título no formato "2 bedrooms in Bairro", distância em km inteiros, e *Shared only after the host hires you.* **Sem** nome do imóvel, rua e acesso | ☐ |
| 4.9 | Host A | Find cleaners: escolher data e horário e abrir View profile de um cleaner | Nome, nota, preço e bio. **Sem** e-mail, telefone ou endereço do cleaner | ☐ |
| 4.10 | Host A | Abrir a limpeza aceita e a vaga com o candidato; ver também o código-fonte | Só nome (e nota, na vaga). **Sem** e-mail, telefone ou endereço do cleaner | ☐ |

## 5. Chat da limpeza

| # | Quem | Ação | Esperado | OK? |
|---|---|---|---|---|
| 5.1 | Host A e cleaner 2 | Trocar uma mensagem na limpeza aceita, com uma palavra fácil de buscar depois (ex.: `aspirador`) | Chega para os dois, e só nessa limpeza | ☐ |
| 5.2 | Host A | Enviar, um de cada vez, um telefone, um e-mail e um link | Cada um é recusado com *Messages can't include ... Keep the conversation on Sabai.* e não entra na conversa. No e-mail o motivo pode sair como *links or websites*: não é bug | ☐ |
| 5.3 | Host B | Colar `/host/bookings/ID` da limpeza do 5.1 | Não encontrada | ☐ |
| 5.4 | Cleaner 1 | Abrir `/cleaner/bookings/ID` com o mesmo ID | Não encontrada | ☐ |
| 5.5 | Admin | Abrir `/admin/bookings/ID` da mesma limpeza | Lê a conversa; não há campo para escrever | ☐ |

## 6. Tickets e ajuda

| # | Quem | Ação | Esperado | OK? |
|---|---|---|---|---|
| 6.1 | Host A | Support → New ticket, escolhendo uma limpeza em Related cleaning | Ticket criado; mostra nome do imóvel e data, **sem** endereço | ☐ |
| 6.2 | Host A | Em New ticket, abrir a lista Related cleaning | Só limpezas do host A | ☐ |
| 6.3 | Host B e cleaner 1 | Abrir `/support_tickets/new?booking_id=ID` com o ID da limpeza aceita | O formulário abre com *No specific cleaning*; a limpeza alheia não está na lista | ☐ |
| 6.4 | Cleaner 2 | Colar a URL do ticket do 6.1 | Não encontrada, mesmo sendo o cleaner da limpeza citada | ☐ |
| 6.5 | Admin | Support tickets → abrir o ticket → responder | Status vira *Answered* | ☐ |
| 6.6 | Host A | Abrir de novo a página do ticket | Resposta assinada como **Sabai team**; sem nome nem e-mail do admin | ☐ |
| 6.7 | Host A | Clicar em Close ticket e confirmar | Status *Closed*; o campo de mensagem some e aparece *This ticket is closed.* | ☐ |
| 6.8 | Host A e cleaner 1 | Abrir Help | Cada um vê perguntas diferentes, do seu perfil | ☐ |

## 7. Busca no topo

Digite sempre na **caixa do topo**, não na barra de endereço. Use termos completos (nome inteiro do imóvel, nome e sobrenome): a busca é por trecho, então `ana` casa com "Copacab**ana**". "Nada encontrado" é a frase *Nothing found for “...”.*

| # | Quem | Ação | Esperado | OK? |
|---|---|---|---|---|
| 7.1 | Host A | Buscar `Copacabana Studio` | Aparece em Cleanings e Properties | ☐ |
| 7.2 | Host A | Buscar `Botafogo Loft` (imóvel do host B) | Nada encontrado | ☐ |
| 7.3 | Host A | Buscar a palavra da mensagem do 5.1 | Aparece em Messages | ☐ |
| 7.4 | Host B | Buscar a mesma palavra | Nada encontrado | ☐ |
| 7.5 | Cleaner 1 | Buscar o nome da rua da limpeza pendente (sem "Rua") | Nada encontrado | ☐ |
| 7.6 | Cleaner 2 | Buscar o nome da rua da limpeza aceita | Nada encontrado: endereço nunca é pesquisado | ☐ |
| 7.7 | Cleaner 1 | Buscar `Ana Souza` (nome do host A) | Nada encontrado | ☐ |
| 7.8 | Host A | Buscar `%%` | Nada encontrado, sem página de erro | ☐ |

## 8. Por último: o endereço some de novo

Estes passos mudam os dados. Rode depois de todo o resto.

| # | Quem | Ação | Esperado | OK? |
|---|---|---|---|---|
| 8.1 | Cleaner 1 | Recusar a limpeza pendente e abrir de novo a página dela | Abre como recusada, **sem** endereço e acesso | ☐ |
| 8.2 | Host A | Cancelar a limpeza aceita e reabrir a página | As mensagens continuam visíveis, aparece *This conversation is archived with the cleaning.* e não há campo para escrever | ☐ |
| 8.3 | Cleaner 2 | Recarregar a página da limpeza cancelada e a URL com `/confirmation` | A página abre **sem** endereço e acesso; a confirmação dá Não encontrada | ☐ |

Depois da rodada, combine com o time como voltar a demo ao estado inicial (os seeds são repetíveis: `bin/rails db:seed`).

## 9. Ações de quem não é dono

Enviar um formulário para a URL de outra pessoa (cancelar, responder, apagar) não dá para fazer só colando endereço. Isso está coberto pelos testes automáticos (`test/integration/qa_access_test.rb`, `test/controllers/booking_messages_test.rb`, `support_tickets_test.rb`, `searches_test.rb`) e pela rodada local abaixo. Em produção, basta confirmar que o CI da `master` está verde.

## Resultado da rodada local (11/12/2026)

Feita com os seeds em um banco descartável, na `master` `648e9a0`, com requisições reais como visitante, host, dois cleaners e admin. Não substitui a rodada em produção.

| Bloco | Verificações | Resultado |
|---|---|---|
| Visitante vai para o login; páginas públicas abrem | 29 | ✅ |
| Host A × dados do host B (ler, editar, cancelar, apagar, responder, fechar) | 11 | ✅ todas "não encontrada"; nada foi alterado |
| Cleaner × limpeza e ticket de outra pessoa (ler, aceitar, cancelar, escrever) | 8 | ✅ todas "não encontrada"; nada foi alterado |
| Host e cleaner fora de `/admin` e do workspace do outro perfil | 24 | ✅ |
| Cada perfil abre as próprias páginas | 23 | ✅ |
| E-mail de cleaner nas telas do host | 30 | ✅ nenhum |
| Endereço e acesso antes do aceite | 4 | ✅ ausentes |
| Endereço depois do aceite | 1 | ✅ presente |
| Busca por endereço (host e cleaners) | 3 | ✅ sem resultado |
| Admin dentro do console e fora do workspace | 24 | ✅ |
| Cadastro enviando `role=admin` | 1 | ✅ a conta nasce como host |

Total: 158 verificações passaram. Outras 12 deram 404 pelo motivo do achado 1.

Depois conferi à parte os passos 2.7 a 2.10, 4.4, 4.7, 4.8, 6.3, 7.7 e 7.8: todos deram o esperado. Não foram conferidos localmente: o JSON do mapa com coordenadas (4.5; sem token do Mapbox a resposta é `{}`), o chat ao vivo entre duas janelas (5.1) e a seção 8.

### Achados

1. **`/admin/hosts`, `/admin/properties` e `/admin/cleaners` respondem 404 para todo mundo**, inclusive para o admin. As rotas existem, mas as telas são dos cards ADM-02 (#33) e ADM-03 (#34), ainda abertos. Não é vazamento, e o menu do admin já esconde os links. Se os cards não entrarem até o freeze, vale tirar as rotas.
2. **Issue #56 (host vê o e-mail do cleaner):** nenhuma tela do host mostrou e-mail de cleaner nesta rodada. Pode ser fechada depois dos passos 4.9 e 4.10 em produção.
3. **`/search?q=%%` digitado na barra de endereço responde 400.** É o comportamento padrão do Rails para URL malformada; pela caixa de busca funciona (passo 7.8).

## Se algo falhar

Abra uma issue com o label `bug` para o dono da raia (tabela no `AGENTS.md`), com: número do passo, conta usada, URL, o que apareceu e um print. Não cole senha nem endereço real.
