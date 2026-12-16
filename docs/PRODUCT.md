# Sabai: especificação de produto

**Clean spaces. Peace of mind.**

Plataforma SaaS que conecta hosts de aluguel por temporada a cleaners profissionais e cuida do turnover entre um hóspede e o próximo: do pedido ao relatório de fotos.

Este documento descreve **o que o produto faz**. O como e o quando estão em [PLAN.md](PLAN.md); os cards e seus critérios de aceite estão nas issues disponíveis no [Kanban](https://github.com/users/Luan-prog-alt/projects/1).

**Legenda de fase:** `MVP` entra na demo de 18/12 (P0) · `MVP+` entra se der tempo (P1) · `Depois` é roadmap, fora destes 10 dias.

---

## 1. Visão do produto

| | |
|---|---|
| **Problema** | Entre o checkout e o próximo check-in o host tem poucas horas para deixar o imóvel pronto. Hoje ele combina por mensagem, não sabe se o cleaner está livre, não acompanha a execução e não tem prova de que ficou pronto. |
| **Para quem** | Hosts com 1 a 5 imóveis e cleaners independentes. |
| **Proposta de valor para o host** | Encontrar um cleaner disponível e confiável em minutos, acompanhar a limpeza e receber a confirmação de que o imóvel está pronto para o hóspede. |
| **Proposta de valor para o cleaner** | Receber pedidos que cabem na sua agenda e no seu bairro, com preço definido por ele, checklist claro e ganhos visíveis. |
| **Diferencial** | Uma recomendação por IA que explica por que aquele cleaner é a melhor opção, sempre com a decisão final do host. |

## 2. Papéis e permissões

| Papel | Quem é | Como entra |
|---|---|---|
| **Host** | Dono ou gestor do imóvel | Cadastro público |
| **Cleaner** | Profissional de limpeza | Cadastro público |
| **Admin master** | Pessoas autorizadas a administrar a plataforma | Criado por seed; não existe cadastro público |

| O que pode fazer | Host | Cleaner | Admin |
|---|:-:|:-:|:-:|
| Gerenciar as próprias propriedades | ✓ | | |
| Ver cleaners disponíveis e seus perfis | ✓ | | ✓ |
| Solicitar e cancelar limpeza | ✓ | | |
| Definir preço, bairros e horários | | ✓ | |
| Aceitar, recusar, iniciar e concluir limpeza | | ✓ | |
| Ver endereço completo e instruções de acesso | ✓ (as suas) | ✓ (após aceitar) | ✓ |
| Avaliar limpeza concluída | ✓ | | |
| Ver todos os usuários, propriedades e bookings | | | ✓ |
| Desativar um cleaner | | | ✓ |
| Mudar o status de um booking alheio | | | ✗ |
| Conversar sobre uma limpeza | ✓ (as suas) | ✓ (as suas) | só leitura |
| Abrir ticket para a plataforma e ler a ajuda do seu perfil | ✓ (os seus) | ✓ (os seus) | responde e encerra |

Regra geral: cada pessoa só enxerga o que é seu. O admin consulta tudo e não age em nome de host ou cleaner, com uma exceção: o "entrar como" do painel de QA, registrado e com prazo (seção 3.6).

---

## 3. Funções por módulo

### 3.1 Conta e acesso

| Função | O que o usuário faz | Regras | Fase | Card |
|---|---|---|---|---|
| Cadastro com perfil | Cria a conta escolhendo host ou cleaner | E-mail único; o perfil admin nunca aparece na tela | MVP | CORE-03 |
| Login e redirecionamento | Entra e cai no próprio portal | Host em `/host`, cleaner em `/cleaner`, admin em `/admin` | MVP | CORE-03 |
| Isolamento de portais | Tenta abrir o portal de outro perfil | Acesso negado, sem expor dados | MVP | CORE-03, QA-01 |
| Meu perfil do host | Em "Meu perfil", numa só página: dados de contato, documentos, links para os imóveis, e-mail e senha, e exclusão da conta | O cadastro não muda: o host completa o perfil depois de entrar. Dados do perfil e credenciais são forms separados; trocar e-mail ou senha exige a senha atual. No "entrar como" do admin, a parte da conta fica oculta | MVP+ | HOST-10 |
| Recuperar senha | Pede um link por e-mail | Padrão do Devise; depende de e-mail configurado em produção | Depois | |

### 3.2 Portal do host

**Propriedades**

| Função | O que o host faz | Regras | Fase | Card |
|---|---|---|---|---|
| Cadastrar propriedade | Informa nome, endereço, bairro, quartos, banheiros | Campos obrigatórios validados | MVP | HOST-01 |
| Notas para o cleaner | Escreve o que o cleaner precisa saber (roupa de cama, cartão de boas-vindas) | Visível ao cleaner no pedido | MVP | HOST-01 |
| Instruções de acesso | Registra como entrar (lockbox, código) | **Privado até o cleaner aceitar** | MVP | HOST-01, CLN-02 |
| Foto da propriedade | Envia uma foto | Opcional | MVP | HOST-01 |
| Editar e remover | Mantém o cadastro atualizado | Só as próprias propriedades | MVP | HOST-01 |

**Agendar uma limpeza**

| Função | O que o host faz | Regras | Fase | Card |
|---|---|---|---|---|
| Escolher data e horário | Define a janela do turnover para uma propriedade | Fim depois do início | MVP | HOST-02 |
| Comparar cleaners | Vê lado a lado preço, nota, número de limpezas | **Só aparecem cleaners livres naquele horário** e ativos | MVP | HOST-02, BOOK-02 |
| Recomendação "Sabai recomenda" | Recebe um cleaner sugerido com o motivo | Ver módulo 3.5 | MVP | AI-01, AI-02 |
| Perfil do cleaner | Abre bio, nota, avaliações e o que a limpeza inclui | Sem dados de contato do cleaner | MVP | HOST-02 |
| Solicitar limpeza | Envia o pedido ao cleaner escolhido | Cria booking `pending`; sem cobrança antes do aceite | MVP | HOST-02 |
| Ordenar e filtrar | Ordena por nota ou preço; filtra por "já trabalhou comigo" e distância | | Depois | |
| Selo de perfil verificado | Completa o perfil (nome, telefone, endereço, CEP, números de RG, CPF e passaporte e os três arquivos) e os imóveis exibem "Perfil verificado" | Hoje "verificado" quer dizer perfil completo: ninguém confere os documentos. Arquivos em PDF, JPEG ou PNG de até 5 MB, com o tipo conferido pelo conteúdo. O selo aparece para o host; nas telas do cleaner, depende da raia DEV 03 | MVP+ | HOST-10 |
| Selos de confiança | Vê "identidade verificada" e "antecedentes" | Exige processo de verificação pelo admin | Depois | |

**Acompanhar e avaliar**

| Função | O que o host faz | Regras | Fase | Card |
|---|---|---|---|---|
| Linha do tempo | Acompanha solicitado → confirmado → em andamento → concluído | Atualiza conforme o cleaner age | MVP | HOST-04 |
| Checklist ao vivo | Vê as tarefas que o cleaner já marcou | Só leitura para o host | MVP | HOST-04 |
| Cancelar | Cancela o pedido | Só enquanto `pending` ou `accepted` | MVP | HOST-04 |
| Relatório de fotos | Vê as fotos enviadas ao fim da limpeza | | MVP+ | CLN-05 |
| Avaliar | Dá nota de 1 a 5 e um comentário | Só depois de concluída; uma avaliação por limpeza | MVP+ | HOST-05 |
| Reagendar | Muda data e horário de um pedido | | Depois | |
| Mensagens com o cleaner | Conversa dentro da plataforma, uma por limpeza | Só host e cleaner daquela limpeza escrevem; link, e-mail, telefone, endereço e apps de contato são bloqueados; ao fim do serviço a conversa vira histórico só de leitura | MVP+ | CHAT-01 |

**Painel do host**

| Função | O que o host vê | Fase | Card |
|---|---|---|---|
| Próximos turnovers | Lista com status; destaque para "precisa de cleaner" | MVP | HOST-03 |
| Minhas propriedades | Cards com a próxima limpeza de cada uma | MVP | HOST-03 |
| Indicadores | Limpezas futuras, concluídas no mês, nota média dos cleaners | MVP | HOST-03 |
| Seu cleaner de confiança | Atalho para o cleaner que mais limpou seus imóveis | Depois | |
| Calendário mensal | Checkouts marcados no mês | Depois | |

### 3.3 Portal do cleaner

**Perfil e disponibilidade**

| Função | O que o cleaner faz | Regras | Fase | Card |
|---|---|---|---|---|
| Perfil profissional | Escreve a bio e define o preço por limpeza | Preço não negativo | MVP | CLN-01 |
| Onde trabalha | Marca os bairros que atende | | MVP | CLN-01 |
| Horário semanal | Define, por dia da semana, início e fim ou folga | Início antes do fim; um horário por dia | MVP | CLN-01 |
| Aberto a oportunidades | Liga e desliga o recebimento de pedidos | | Depois | |
| Tipos de imóvel | Escolhe o tamanho de imóvel que aceita | | Depois | |

**Pedidos**

| Função | O que o cleaner faz | Regras | Fase | Card |
|---|---|---|---|---|
| Lista de pedidos | Vê os pedidos novos, com imóvel, data e valor | Só os pedidos enviados a ele | MVP | CLN-02 |
| Detalhes do pedido | Vê bairro, tamanho, notas do host e checklist | **Endereço completo e acesso ficam ocultos** | MVP | CLN-02 |
| Aceitar | Confirma o pedido | Recusado se ele já tiver outro booking no horário; dois aceites simultâneos, só um passa | MVP | CLN-02, BOOK-01 |
| Recusar | Declina o pedido | O host é avisado pelo status e pode pedir a outro cleaner | MVP | CLN-02 |
| Expiração em 12 horas | Pedido sem resposta expira sozinho | Exige tarefa agendada | Depois | |

**Executar a limpeza**

| Função | O que o cleaner faz | Regras | Fase | Card |
|---|---|---|---|---|
| Ver como entrar | Acessa endereço e instruções de acesso | Liberado ao aceitar | MVP | CLN-02 |
| Iniciar | Marca o início da limpeza | Só para booking `accepted`; registra a hora | MVP | CLN-04 |
| Checklist | Marca cada tarefa sem recarregar a página | Tarefas padrão criadas junto com o booking | MVP | CLN-04, BOOK-03 |
| Concluir | Encerra a limpeza | **Bloqueado enquanto houver tarefa pendente** | MVP | CLN-04, BOOK-03 |
| Fotos | Envia fotos do imóvel pronto | Várias fotos por limpeza | MVP+ | CLN-05 |
| Relatar problema | Avisa o host de algo errado no imóvel | | Depois | |

**Painel do cleaner**

| Função | O que o cleaner vê | Fase | Card |
|---|---|---|---|
| Meu dia | Limpezas de hoje com status | MVP | CLN-03 |
| Pedidos aguardando | Destaque para o que precisa de resposta | MVP | CLN-03 |
| Ganhos da semana | Soma das limpezas concluídas | MVP | CLN-03 |
| Gráfico de ganhos por dia | Barras de segunda a domingo | Depois | |
| Previsão de repasse | Data em que o valor cai na conta | Depois | |

### 3.4 Motor de booking

É o coração do produto e a única parte que decide o que pode acontecer com uma limpeza. Host e cleaner nunca alteram o status direto.

| Estado | Significa | Quem leva para cá |
|---|---|---|
| `pending` | Pedido enviado, aguardando resposta | Host, ao solicitar |
| `accepted` | Cleaner confirmou | Cleaner |
| `declined` | Cleaner recusou | Cleaner |
| `in_progress` | Limpeza em andamento | Cleaner |
| `completed` | Checklist completo e limpeza encerrada | Cleaner |
| `cancelled` | Host desistiu antes do início | Host |

| Regra | Efeito | Fase | Card |
|---|---|---|---|
| Transições válidas | Só os caminhos da tabela acima; o resto é recusado | MVP | BOOK-01 |
| Sem sobreposição | Um cleaner não tem duas limpezas no mesmo horário; uma propriedade também não | MVP | BOOK-01 |
| Aceite seguro | O aceite revalida a agenda dentro de uma transação | MVP | BOOK-01 |
| Elegibilidade | Cleaner só é oferecido se tiver horário naquele dia da semana e estiver livre e ativo | MVP | BOOK-02 |
| Conclusão completa | Não conclui com tarefa pendente | MVP | BOOK-03 |
| Preço congelado | O valor do booking é o preço do cleaner no momento do pedido | MVP | BOOK-01 |

### 3.5 IA assistiva

| Função | O que acontece | Fase | Card |
|---|---|---|---|
| Recomendação de cleaner | Entre os cleaners elegíveis, a IA indica um e explica o motivo em uma frase | MVP | AI-01 |
| Decisão humana | A recomendação é um card na tela; o pedido só existe quando o host clica | MVP | AI-01 |
| Fallback | Se a IA falhar ou demorar, o card mostra o cleaner mais bem avaliado | MVP | AI-02 |
| Resumo das avaliações | A IA resume o que os hosts dizem de um cleaner | Depois | |
| Conferência das fotos | A IA verifica se as fotos cobrem o checklist | Depois | |
| Assistente de ajuda | Host e cleaner perguntam como o Sabai funciona. A busca (pgvector e palavras) acha as entradas da ajuda do perfil e a IA seleciona os trechos revisados a exibir, inclusive ajuda complementar do mesmo perfil (RAG). Pergunta com dado pessoal é barrada, e sem resposta a tela sugere abrir um ticket | MVP | AI-03, AI-04, AI-05 |
| Assistente com dados e ações | Host e cleaner perguntam pelas próprias limpezas (lista, resumo, pedidos à espera) e pedem ações (solicitar limpeza, publicar vaga, cancelar, avaliar, disponibilidade). A IA só identifica a intenção; o sistema consulta os dados de quem perguntou e mostra um link para a tela onde a pessoa confirma | MVP | AI-06 |
| Chat da landing | Visitante sem conta pergunta como o Sabai funciona, em até 5 mensagens. A IA responde só com o texto público do produto e sugere se a pessoa parece host ou cleaner; a quinta resposta traz o convite ao cadastro nesse perfil | MVP | AI-07 |
| Home-2 | Landing paralela em `/home-2`, mantida pelo DEV 01 como reserva, sem substituir a home. Usa o mesmo chat e o mesmo mapa da landing, com limite de 10 mensagens, filtro de caracteres e a ajuda de host e cleaner junto do texto público (RAG). O mapa é o Mapbox inclinado em 3D, com contagens por área | Reserva | HOME-2 |
| Mapa da landing | Ao lado do chat, um mapa mostra áreas aproximadas com imóveis (pins verdes) e cleaners (pins magenta). A conversa decide o que aparece: quem parece host vê cleaners, quem parece cleaner vê imóveis. Com permissão, o mapa centraliza perto do visitante | MVP | AI-08 |
| Conversa com várias trocas e ações feitas pelo chat | O assistente lembrar da pergunta anterior ou gravar em nome da pessoa | Depois | |

Limites fixos da IA: recebe só candidatos já filtrados pelo sistema; devolve um identificador e um texto; o sistema confere o identificador; nunca grava nada; nunca recebe endereço, código de acesso ou dados de hóspede.

Limites do assistente de ajuda: recebe só o texto da ajuda do perfil e a pergunta já filtrada, sem nome, conta ou registro do banco; devolve referências às entradas, que o sistema confere antes de exibir a tradução revisada; nunca grava nada. Sem a chave da OpenAI ou em qualquer falha, mostra as entradas da ajuda achadas pela busca por palavras. O painel do admin conta, sem guardar texto de pergunta, onde a ajuda não respondeu. Nas perguntas sobre a conta, a IA recebe só a pergunta, o perfil e a data de hoje, e devolve uma intenção de uma lista fechada, com data, horário e nome de imóvel quando citados; o sistema confere cada campo, compara o nome só com os imóveis de quem perguntou e nunca grava: a ação acontece na tela que o link abre.

Limites do chat da landing: é público e não acessa dado de conta; a IA recebe só o texto público (`config/public_help.yml`) e a mensagem atual já filtrada, sem as anteriores; a IA seleciona entradas do HELP público e o Rails valida a seleção antes de exibir o texto aprovado, sem link; nada do que o visitante escreve é gravado, e a conversa some ao sair da página. Mensagem com dado pessoal ou que tenta mudar o papel do assistente é barrada antes da IA. O limite de 5 mensagens é contado na sessão do navegador e serve à experiência; o que limita o custo é o teto diário de chamadas à IA (300 por padrão, `VISITOR_CHAT_DAILY_CALLS`; com 0 o chat responde só pelo texto público), que é global e pode ser esgotado por terceiros, caso em que o chat segue respondendo pelo texto público até o dia virar. Há ainda freios por IP, contados na memória de cada processo, sem que o app grave o IP em banco ou na observabilidade. Sem a chave da OpenAI ou em qualquer falha, a resposta é a entrada mais próxima do texto público. Uma seleção incorreta pode exibir uma entrada pública que não responde à pergunta.

Limites do mapa da landing: é público e devolve só contagens por célula de cerca de 1 km (tipo, centro da célula e quantidade), sem nome, e-mail, identificador, preço ou endereço. A posição do visitante é pedida só quando ele clica em usar a localização e não é enviada ao Sabai nem guardada; sem permissão, o mapa mostra todas as áreas. O mapa é desenhado pelo Mapbox, que recebe do navegador do visitante os pedidos das imagens da região mostrada, inclusive depois de centralizar. O mapa lê só uma população fictícia criada pelos seeds, 100 hosts com um imóvel e 200 cleaners em bairros do Rio (`db/seeds/map_population.rb`): nenhuma conta de verdade aparece nele. Ninguém entra nessas contas, os cleaners ficam desativados e não recebem pedidos, e elas contam nos totais do painel do admin. Mostrar dado real nesse mapa é decisão futura do time e pede contagem mínima por área.

### 3.6 Console do admin master

| Função | O que o admin faz | Regras | Fase | Card |
|---|---|---|---|---|
| Acesso restrito | Entra em `/admin` | Host e cleaner são barrados | MVP | ADM-01 |
| Contas administrativas | Contas autorizadas criadas por seed | Credenciais em variáveis de ambiente | MVP | ADM-01 |
| Visão geral | Vê totais de hosts, cleaners, propriedades e bookings por status | Números do banco | MVP+ | ADM-05 |
| Hosts e propriedades | Consulta quem são os hosts e seus imóveis | Só leitura | MVP+ | ADM-02 |
| Cleaners | Consulta nota, preço e volume; ativa e desativa | Cleaner desativado some das buscas e não se candidata a vagas | MVP+ | ADM-03 |
| Bookings | Lista com filtro por status e detalhe completo | Só leitura, fora do "entrar como" | MVP+ | ADM-04 |
| Verificação de cleaners | Aprova identidade e antecedentes | | Depois | |
| Observabilidade | Servidores, segurança, uso de tokens e qualidade da IA (dev console do Figma) | | Depois | |
| Painel de teste e QA | Em `/admin/qa`: retrato de back, servidor, front e GitHub; visitas por página e perfil; ações com erro ou lentidão; mapa de calor por dia e hora | Só contagens e nomes de código; da pessoa, só o perfil; GitHub por links, sem token | MVP+ | OPS-02 |
| Entrar como host ou cleaner | Pelo painel de QA, o admin usa a conta de um host ou cleaner para testar | Nunca conta de admin; cada entrada fica registrada; expira em 30 minutos; aviso em todas as telas; e-mail, senha e exclusão da conta ficam com o dono; o que for feito fica em nome da conta | MVP+ | OPS-02 |

### 3.7 Mural de vagas

Segundo caminho para um booking nascer: em vez de escolher o cleaner, o host publica a vaga e os cleaners se candidatam. Entrou depois do corte do MVP, a pedido do time.

| Função | O que faz | Regras |
|---|---|---|
| Publicar vaga | O host escolhe imóvel, data, horário, preço sugerido e uma nota, e confirma o pagamento num checkout simulado | Só imóvel do próprio host; data futura; início e fim no mesmo dia; início no horário de checkout do hóspede ou depois; a vaga só aparece no mural depois do checkout, que não cobra nada (seção 5) |
| Find jobs | O cleaner vê as vagas abertas que cabem na agenda dele | Mostra bairro, tamanho, horário, checkout do hóspede, preço sugerido, fotos e checklist do imóvel. **Nome do imóvel, endereço, acesso e dados do host ficam ocultos** até a contratação; o cadastro avisa o host para não usar foto que identifique o endereço |
| Job details e candidatura | O cleaner se candidata com o próprio preço e uma mensagem | Uma candidatura por vaga; pode retirar e reenviar enquanto a vaga está aberta |
| Escolher candidato | O host compara preço sugerido e preço proposto e contrata um | Cria o booking já `accepted`, pelo `Booking.request!` e `accept!`, no preço proposto; os outros candidatos são recusados |
| Cancelar vaga | O host fecha a vaga sem contratar | Enquanto aguarda pagamento ou está `open` |
| Checklist do imóvel | O host escreve as tarefas de limpeza do imóvel, uma por linha | Até 20 itens de 120 caracteres; vira o checklist de cada booking do imóvel; vazio, vale a lista padrão. No pedido direto, o cleaner também vê checklist e fotos antes de aceitar |

**Repasse ao cleaner (estimativa).** A tela de detalhes mostra quanto o cleaner receberia depois das taxas. É só cálculo: o Sabai continua sem cobrar nem transferir dinheiro (seção 5). Os percentuais são de exemplo e ficam em `app/models/payout_estimate.rb`.

| Linha | Standard | Plus |
|---|---|---|
| Taxa da plataforma | 8% | 8% |
| Infraestrutura | 2% | 2% |
| Taxa de transação | 3,5% | 3,5% |
| Antecipação e selo de destaque | | 4% |
| **Total descontado** | **13,5%** | **17,5%** |
| Prazo do repasse | 30 dias depois da limpeza | 1 dia útil depois da limpeza |
| Lista de candidatos do host | Posição normal | Selo "Featured" e primeiro lugar |

### 3.8 Automação (roadmap)

Nada deste módulo entra no MVP. Está aqui porque é o caminho natural do produto e já aparece no Figma.

| Função | O que faria |
|---|---|
| Calendário do Airbnb | Importa os checkouts automaticamente |
| Auto-cleaning | Agenda o cleaner preferido depois de cada checkout, sem o host pedir |
| Aceite automático | O cleaner aceita sozinho os pedidos de hosts recorrentes |
| Regra de substituição | O que fazer se o cleaner preferido não puder ("me pergunte antes") |

### 3.9 Mensagens, suporte e ajuda

Entrou a pedido do time, em 11/12/2026.

| Função | O que faz | Regra | Fase | Card |
|---|---|---|---|---|
| Conversa da limpeza | Host e cleaner conversam dentro do booking | Uma conversa por booking; contato externo é bloqueado; arquivada ao fim do serviço | MVP+ | CHAT-01 |
| Ticket para a plataforma | Host ou cleaner abre dúvida, falha, sugestão ou reclamação | Só quem abriu e o admin enxergam; pode citar uma limpeza própria | MVP+ | CHAT-02 |
| Fila do admin | Admin lê, responde e encerra tickets | Responde como equipe Sabai; não age em nome de host ou cleaner | MVP+ | CHAT-02 |
| Ajuda (FAQ) | Perguntas frequentes do perfil de quem está logado | Host e cleaner veem listas separadas; conteúdo em `config/faq.yml` | MVP+ | CHAT-02 |
| Busca do topo | Campo ao lado do avatar procura na ajuda, nos tickets, nas limpezas, nos imóveis, nas vagas e nas mensagens | Só dados de quem está logado; endereço e instruções de acesso não são pesquisados nem exibidos; o cleaner só acha vagas a que se candidatou, pelo bairro | MVP+ | CHAT-03 |

---

## 4. Jornada de ponta a ponta

1. **Host** cadastra o Sunset loft com notas e instruções de acesso.
2. **Cleaner** define preço, bairros e horário semanal.
3. **Host** escolhe quarta, 11h às 13h, e compara os cleaners livres.
4. **Sabai recomenda** um cleaner e diz por quê; o host decide e solicita.
5. **Cleaner** vê o pedido, sem o endereço completo, e aceita. O acesso é liberado.
6. **Cleaner** inicia, marca o checklist e conclui. O host acompanha cada passo.
7. **Host** avalia. A nota passa a compor o perfil do cleaner.
8. **Admin master** vê a limpeza concluída nos totais da plataforma.

Este é também o roteiro da demo.

## 5. Modelo de negócio

| Item | Situação |
|---|---|
| **Taxa de serviço** | O Figma mostra 10% sobre o valor da limpeza, paga pelo host (US$ 95 + US$ 9,50). É o modelo de referência. |
| **No MVP** | Sem cobrança: o preço é só um número no booking e "pago" é texto na tela. |
| **Cobrança real** | Depois, com um provedor de pagamento: cobra o host na confirmação e repassa ao cleaner após a conclusão. |
| **Assinatura** | Hipótese a validar, ainda não decidida: plano mensal para hosts com auto-cleaning e vários imóveis. |

A moeda inicial é o dólar, como no Figma. Vale confirmar com o time antes do D2, porque afeta seeds e telas.

## 6. Indicadores do produto

| Indicador | Como se calcula | Onde aparece |
|---|---|---|
| **Limpezas concluídas** (principal) | Bookings `completed` | Admin · visão geral |
| Taxa de aceite | Aceitos ÷ pedidos enviados | Depois |
| Tempo até a confirmação | Do pedido ao aceite | Depois |
| Nota média | Média das avaliações | Perfil do cleaner, painel do host |
| Recorrência | Hosts com mais de uma limpeza com o mesmo cleaner | Depois |
| Uso da recomendação | Pedidos feitos ao cleaner recomendado ÷ total | Depois |

## 7. Requisitos da plataforma

| Tema | Compromisso |
|---|---|
| **Privacidade** | Para o cleaner designado, endereço completo e instruções de acesso são liberados após o aceite, conforme a tabela de permissões. Nenhum dado pessoal real nos seeds. Os documentos do host são só dele: números de RG, CPF e passaporte gravados cifrados (chaves `ACTIVE_RECORD_ENCRYPTION_*` nas config vars do Heroku, que não podem ser trocadas nem apagadas), arquivos no armazenamento autenticado e sem link de download na tela; nada disso vai para o LLM nem para a observabilidade. |
| **Segurança** | Autorização em toda tela; senhas com Devise; chaves fora do código; nenhuma ação sensível por GET. |
| **Disponibilidade** | Uma aplicação, um banco, deploy automático a cada merge. A página funciona mesmo com a IA fora do ar. |
| **Dispositivos** | Desenhado para desktop, como no Figma; todas as telas funcionam no celular. |
| **Idioma** | O Figma está em inglês. Confirmar com o time se a interface segue em inglês. |

## 8. Roadmap

| Fase | Quando | O que entrega |
|---|---|---|
| **MVP** | 07 a 18/12/2026 | Módulos 3.1 a 3.5 e o acesso do admin: o fluxo completo da jornada acima |
| **MVP+** | Se sobrar tempo até 16/12 | Avaliações, fotos e as telas do admin |
| **Pagamentos** | Depois | Cobrança real, taxa de serviço e repasse |
| **Confiança** | Depois | Verificação de cleaners, notificações, expiração de pedidos |
| **Automação** | Depois | Calendário do Airbnb e auto-cleaning (módulo 3.7) |
| **Operação** | Depois | Observabilidade no console do admin; mais funções de IA |
