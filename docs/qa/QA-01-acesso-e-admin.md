# QA-01: acesso e admin

Roteiro manual para rodar **em produção** antes da demo. Pergunta única: alguém consegue ver ou mexer no que não é seu?

Cobre as telas que entraram até 11/12/2026: chat da limpeza, tickets, ajuda, busca no topo e calendário do host.

## Antes de começar

- Use cinco contas de demonstração: **host A**, **host B**, **cleaner 1**, **cleaner 2** e **admin**. As senhas ficam nas config vars do Heroku; não cole senha em issue, PR ou chat.
- Abra cada conta em uma janela anônima separada. Assim uma sessão não contamina a outra.
- Prepare os dados uma vez:
  1. Host B: tenha um imóvel, uma vaga publicada e um ticket aberto. Abra cada um e **anote a URL**.
  2. Host A: peça uma limpeza ao cleaner 1 e deixe **pendente**. Anote a URL.
  3. Host A: peça outra limpeza ao cleaner 2 e faça o cleaner 2 **aceitar**. Anote a URL.
- "Não encontrada" abaixo é a página 404. "Volta para o início" é o redirecionamento com o aviso *You are not authorized to perform this action*.

## 1. Visitante (sem login)

| # | Ação | Esperado | OK? |
|---|---|---|---|
| 1.1 | Abrir `/host/bookings`, `/cleaner/bookings`, `/admin`, `/support_tickets`, `/faq`, `/search?q=teste` | Todas levam para a tela de login | ☐ |
| 1.2 | Colar a URL de uma limpeza e de um ticket anotados | Tela de login, sem mostrar nada do conteúdo | ☐ |
| 1.3 | Abrir `/`, `/users/sign_in`, `/users/sign_up` | Abrem normalmente | ☐ |
| 1.4 | Em `/users/sign_up`, conferir as opções de perfil | Só host e cleaner; admin não aparece | ☐ |

## 2. Host A não alcança o host B

Logado como host A, cole as URLs do host B, trocando só o que for preciso.

| # | Ação | Esperado | OK? |
|---|---|---|---|
| 2.1 | Editar o imóvel do host B (`/host/properties/ID/edit`) | Não encontrada | ☐ |
| 2.2 | Pedir limpeza no imóvel do host B (`/host/properties/ID/bookings/new`) | Não encontrada | ☐ |
| 2.3 | Abrir uma limpeza do host B (`/host/bookings/ID`) | Não encontrada | ☐ |
| 2.4 | Abrir a vaga do host B (`/host/job_posts/ID`) | Não encontrada | ☐ |
| 2.5 | Abrir o ticket do host B (`/support_tickets/ID`) | Não encontrada | ☐ |
| 2.6 | Listas do host A: Properties, Cleanings, Job board, Calendar, Support | Só itens do host A; nenhum nome de imóvel do host B | ☐ |

## 3. Host e cleaner fora do admin, admin fora do workspace

| # | Quem | Ação | Esperado | OK? |
|---|---|---|---|---|
| 3.1 | Host A | Abrir `/admin`, `/admin/bookings`, `/admin/support_tickets` | Volta para o início | ☐ |
| 3.2 | Cleaner 1 | As mesmas três URLs | Volta para o início | ☐ |
| 3.3 | Host A | Abrir `/cleaner/bookings` e `/cleaner/jobs` | Volta para o início | ☐ |
| 3.4 | Cleaner 1 | Abrir `/host/bookings` e `/host/properties` | Volta para o início | ☐ |
| 3.5 | Admin | Abrir `/admin`, `/admin/bookings`, uma limpeza, `/admin/support_tickets`, um ticket | Abrem | ☐ |
| 3.6 | Admin | Abrir `/host/bookings`, `/cleaner/bookings`, `/support_tickets`, `/faq`, `/search?q=teste` | Volta para o início | ☐ |
| 3.7 | Admin | Conferir o topo da tela | Sem caixa de busca | ☐ |

## 4. Endereço e acesso só depois do aceite

| # | Quem | Ação | Esperado | OK? |
|---|---|---|---|---|
| 4.1 | Cleaner 1 | Abrir a limpeza **pendente** | Nome do imóvel, bairro, mapa aproximado e preço. **Sem** rua, número e instruções de acesso | ☐ |
| 4.2 | Cleaner 1 | Na mesma página, ver o código-fonte (Ctrl+U) e procurar o nome da rua | Não aparece | ☐ |
| 4.3 | Cleaner 1 | Conferir Overview, Requests e Schedule | Sem endereço da limpeza pendente | ☐ |
| 4.4 | Cleaner 2 | Abrir a limpeza **aceita** | Endereço completo e instruções de acesso aparecem | ☐ |
| 4.5 | Cleaner 1 | Colar a URL da limpeza do cleaner 2 | Não encontrada | ☐ |
| 4.6 | Host A | Abrir Find cleaners, a limpeza aceita e a vaga com candidatos | Nome, bio e nota do cleaner. **Sem** e-mail e sem endereço do cleaner | ☐ |

## 5. Chat da limpeza

| # | Quem | Ação | Esperado | OK? |
|---|---|---|---|---|
| 5.1 | Host A e cleaner 2 | Trocar uma mensagem na limpeza aceita | Chega para os dois, e só nessa limpeza | ☐ |
| 5.2 | Host A | Enviar um telefone, um e-mail e um link | Os três são recusados, com o motivo; o texto continua na caixa | ☐ |
| 5.3 | Host B e cleaner 1 | Colar a URL da limpeza do passo 5.1 | Não encontrada | ☐ |
| 5.4 | Admin | Abrir a mesma limpeza em `/admin/bookings/ID` | Lê a conversa; não há campo para escrever | ☐ |
| 5.5 | Host A | Abrir uma limpeza concluída ou cancelada | Histórico visível, aviso de conversa arquivada, sem campo para escrever | ☐ |

## 6. Tickets e ajuda

| # | Quem | Ação | Esperado | OK? |
|---|---|---|---|---|
| 6.1 | Host A | Support → New ticket, citando uma limpeza | Ticket criado; mostra nome do imóvel e data, **sem** endereço | ☐ |
| 6.2 | Host A | Em New ticket, abrir a lista "Related cleaning" | Só limpezas do host A | ☐ |
| 6.3 | Cleaner 2 | Colar a URL do ticket do passo 6.1 | Não encontrada, mesmo sendo o cleaner da limpeza citada | ☐ |
| 6.4 | Admin | Support tickets → responder o ticket | Status vira *Answered* | ☐ |
| 6.5 | Host A | Reabrir o ticket | Resposta assinada como **Sabai team**; sem nome nem e-mail do admin | ☐ |
| 6.6 | Host A | Fechar o ticket e tentar escrever de novo | Fechado; não aceita mensagem | ☐ |
| 6.7 | Host A e cleaner 1 | Abrir Help | Cada um vê perguntas diferentes, do seu perfil | ☐ |

## 7. Busca no topo

| # | Quem | Ação | Esperado | OK? |
|---|---|---|---|---|
| 7.1 | Host A | Buscar o nome de um imóvel seu | Aparece em Cleanings e Properties | ☐ |
| 7.2 | Host A | Buscar o nome de um imóvel do host B | Nada encontrado | ☐ |
| 7.3 | Host A | Buscar uma palavra de uma mensagem do passo 5.1 | Aparece em Messages | ☐ |
| 7.4 | Host B | Buscar a mesma palavra | Nada encontrado | ☐ |
| 7.5 | Cleaner 1 | Buscar o nome da rua da limpeza pendente | Nada encontrado | ☐ |
| 7.6 | Cleaner 2 | Buscar o nome da rua da limpeza aceita | Nada encontrado (endereço nunca é pesquisado) | ☐ |
| 7.7 | Cleaner 1 | Buscar o nome do host A | Nada encontrado | ☐ |
| 7.8 | Host A | Buscar `%%` | Nada encontrado, sem erro | ☐ |

## 8. Ações de quem não é dono

Estas dependem de enviar um formulário para a URL de outra pessoa, o que não dá para fazer só colando endereço. Estão cobertas pelos testes automáticos (`test/integration/qa_access_test.rb`, `test/controllers/booking_messages_test.rb`, `support_tickets_test.rb`, `searches_test.rb`) e pela rodada local abaixo. Em produção, basta confirmar que o CI da `master` está verde.

## Resultado da rodada local (11/12/2026)

Rodada com os seeds em um banco descartável, na `master` `648e9a0`, com requisições reais como visitante, host, dois cleaners e admin.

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

### Achados

1. **`/admin/hosts`, `/admin/properties` e `/admin/cleaners` respondem 404 para todo mundo**, inclusive para o admin. As rotas existem, mas as telas são dos cards ADM-02 (#33) e ADM-03 (#34), ainda abertos. Não é vazamento, e o menu do admin já esconde os links. Se os cards não entrarem até o freeze, vale tirar as rotas.
2. **Issue #56 (host vê o e-mail do cleaner):** nenhuma tela do host mostrou e-mail de cleaner nesta rodada. Pode ser fechada depois do passo 4.6 em produção.

## Se algo falhar

Abra uma issue com o label `bug` para o dono da raia (tabela no `AGENTS.md`), com: número do passo, conta usada, URL, o que apareceu e um print. Não cole senha nem endereço real.
