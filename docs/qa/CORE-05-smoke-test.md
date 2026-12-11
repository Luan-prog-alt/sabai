# CORE-05: smoke test em produção

Roteiro manual do **fluxo feliz inteiro**, para rodar em produção antes da demo. Pergunta única: um host consegue pedir uma limpeza e chegar até a avaliação, sem nada quebrar no caminho?

O [QA-01](QA-01-acesso-e-admin.md) cobre o oposto (quem não pode ver o quê). Este cobre o caminho que a demo percorre.

## Antes de começar

**Contas** (as da história da demo; a senha fica na config var do Heroku, nunca em issue, PR ou chat):

| Papel | Conta | Senha |
|---|---|---|
| Host | `alex.host@sabai.test` (Alex Rivera) | `SABAI_DEMO_PASSWORD` |
| Cleaner | `maria.cleaner@sabai.test` (Maria Santos) | `SABAI_DEMO_PASSWORD` |

Abra cada conta em uma janela anônima separada e deixe as duas lado a lado.

**Horário.** A limpeza do teste precisa ser **hoje**, porque o sistema só deixa iniciar no dia marcado. Três regras decidem o horário:

- A Maria atende das 08:00 às 18:00 (horário de Brasília). O horário inteiro tem de caber nessa janela.
- O início tem de estar no futuro. Marque para daqui a 30 minutos ou mais.
- A limpeza só pode ser concluída **antes do horário de término**. O roteiro leva uns 10 minutos.
- O campo *End time* se preenche sozinho com 2 horas depois do início (a duração padrão do imóvel). Pode deixar assim, ou digitar outro término por cima.

Exemplo: se agora são 14:00, marque 14:45 a 16:45. Com 2 horas de duração, o último início possível é 16:00; encurtando o término à mão para 1 hora, dá para começar até as 17:00.

**Efeito nos dados.** O roteiro deixa uma limpeza concluída e uma avaliação a mais na conta da Maria. O cartão dela passa de 1 para 2 limpezas. Isso não atrapalha a demo: a limpeza concluída não ocupa a agenda dela.

## Roteiro

Marque cada passo. Se o resultado for diferente do esperado, pare, anote o passo e abra uma issue para o dono da raia.

### 1. Host pede a limpeza

| # | Quem | Faça | Esperado |
|---|---|---|---|
| 1 | Alex | Entre e abra **Find cleaners** | Tela *Find cleaners* com o imóvel **Sunset Loft** |
| 2 | Alex | Em *Cleaning date* escolha hoje, em *Start time* digite o início no formato 24h (ex.: `14:45`), confira o *End time* e clique em **Find cleaners** | Aparecem cartões de cleaners; **Maria Santos** está na lista com nota, número de limpezas, preço *$95.00 / cleaning* e *Available for this period* |
| 3 | Alex | Abra **View profile** no cartão da Maria | Mostra a bio e a avaliação já existente. Não mostra e-mail nem telefone |
| 4 | Alex | Clique em **Select cleaner** no cartão da Maria e, em *Booking summary*, clique em **Request cleaning** | Aviso *Cleaning requested.* A página da limpeza abre com status **Pending**, preço $95.00 e o checklist com 4 itens, cada um com o círculo vazio |

Anote a URL da limpeza: `/host/bookings/ID`. A Maria abre a mesma em `/cleaner/bookings/ID`.

### 2. Cleaner recebe e aceita

| # | Quem | Faça | Esperado |
|---|---|---|---|
| 5 | Maria | Entre e abra **Requests** | O pedido aparece em *Pending (1)*, com Sunset Loft, Leblon, *Host: Alex Rivera*, horário e $95.00 |
| 6 | Maria | Clique em **View details** | Status **Pending**. Em *Address* aparece *Available after accepting the booking.* O endereço e as instruções de acesso **não** aparecem |
| 7 | Maria | Clique em **Accept** | Aviso *Booking accepted.* e status **Accepted**. Em *Cleaning details* aparecem agora o endereço completo (*Address*) e as instruções de acesso (*Access instructions*) |
| 7b | Maria | Abra **My Schedule** e clique em **View confirmation** na limpeza | Tela *You're booked, Maria!* com data, horário, preço e, em *Property access*, o endereço e as instruções |
| 8 | Alex | Olhe a página da limpeza (sem recarregar; se não mudar em alguns segundos, recarregue) | Status **Accepted** |

### 3. Cleaner inicia

O botão de iniciar tem dois comportamentos. De 10 minutos antes até 30 minutos depois do horário marcado, a limpeza começa na hora. Fora dessa janela, o host precisa aprovar.

| # | Quem | Faça | Esperado |
|---|---|---|---|
| 9 | Maria | Na tela de confirmação, clique em **View job checklist** (ou abra a URL da limpeza) | Status **Accepted**, botão **Start Cleaning**, endereço e acesso visíveis. Fora da janela, aparece *Host approval required* abaixo do botão |
| 10 | Maria | Clique em **Start Cleaning** | **Dentro da janela:** aviso *Cleaning started.* e status **In progress**; pule para o passo 13. **Fora da janela:** aparece *Waiting for host approval* e o status continua **Accepted** |
| 11 | Alex | Olhe a página da limpeza | Bloco *Cleaning start request* com o horário marcado, o horário pedido e os botões **Accept** e **Decline** |
| 12 | Alex | Clique em **Accept** | Aviso *Start request approved* e status **In progress** |

### 4. Checklist e conclusão

| # | Quem | Faça | Esperado |
|---|---|---|---|
| 13 | Maria | Olhe a página da limpeza | Status **In progress**. Cada item do checklist tem o botão **Mark done**. Não há botão de concluir; aparece *Complete all checklist items to finish.* |
| 14 | Maria | Clique em **Mark done** em um item | Aviso *Checklist task completed.* O círculo do item fica preenchido com um check e o botão **Mark done** some dele |
| 15 | Alex | **Recarregue** a página da limpeza (o checklist não atualiza sozinho) | O mesmo item aparece com o círculo marcado para o host |
| 16 | Maria | Marque os outros três itens | Os quatro círculos marcados. Aparece o botão **Complete cleaning** |
| 17 | Maria | Clique em **Complete cleaning** | Aviso *Cleaning completed.* Status **Cleaning Done**. A conversa fica arquivada |
| 18 | Maria | Abra **Overview** | A limpeza aparece em *Completed* com $95.00, e *This week's earnings* inclui esse valor |

### 5. Host avalia

| # | Quem | Faça | Esperado |
|---|---|---|---|
| 19 | Alex | Olhe a página da limpeza | Status **Cleaning Done**, os quatro itens do checklist marcados e o formulário *Review your cleaner* |
| 20 | Alex | Escolha a nota, escreva um comentário e clique em **Submit review** | Aviso *Review submitted.* O formulário dá lugar a *Your review* com a nota e o comentário |
| 21 | Alex | Recarregue a página | Continua mostrando *Your review*; não há como avaliar de novo |
| 22 | Alex | Em **Find cleaners**, busque um horário de amanhã e veja o cartão da Maria | A contagem de limpezas subiu em 1 e a nova avaliação aparece em **View profile** |

## Resultado

Registre na issue do card: data, quem rodou, release do Heroku (`heroku releases -a sabai -n 1`) e, se algum passo falhou, o número dele e o que apareceu.

## Rodada local

O roteiro foi percorrido em 11/12/2026 na `master` (`83eb29e`), com os seeds em um banco descartável, por requisições HTTP reais contra um servidor local: todos os passos com o resultado esperado. A limpeza foi marcada com 52 minutos de antecedência, então o caminho exercitado no início foi o da aprovação do host (passos 10 a 12).

Não verificado localmente, e por isso vale atenção em produção:

- **Atualização ao vivo** (passos 8 e 11): a rodada local recarregou as páginas. Em produção, a tela deve mudar sozinha quando o status muda ou chega um pedido de início.
- **Cliques na tela** (seletor de data e hora, **Select cleaner**): a rodada local enviou os formulários direto, sem o navegador.
- **Início dentro da janela** (primeira metade do passo 10): só o caminho com aprovação foi exercitado.

Um passo extra confirmou a regra do checklist: pedir a conclusão com itens pendentes devolve *All checklist tasks must be completed first* e o status não muda.
