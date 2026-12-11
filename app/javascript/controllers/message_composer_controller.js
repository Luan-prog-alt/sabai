import { Controller } from "@hotwired/stimulus"

// Quando a outra pessoa escreve, a página se atualiza sozinha. Este controller impede que essa
// atualização apague o rascunho. Depois de um envio aceito, o servidor muda o contador de
// mensagens enviadas: aí a caixa é liberada para voltar vazia.
export default class extends Controller {
  static values = { sent: Number }

  keepDraft(event) {
    const incoming = event.detail.newElement
    if (!incoming || this.element.value === "") return
    if (Number(incoming.dataset.messageComposerSentValue) === this.sentValue) event.preventDefault()
  }
}
