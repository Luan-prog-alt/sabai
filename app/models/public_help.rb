# O texto público que o chat da landing conhece, em config/public_help.yml. Não há tabela:
# o conteúdo muda por PR, com review. Nenhum dado de conta entra aqui.
class PublicHelp
  AUDIENCES = %w[host cleaner].freeze

  # audience: "host", "cleaner" ou nil quando a entrada fala com os dois.
  Entry = Struct.new(*Faq::Entry.members, :audience, keyword_init: true) do
    include Faq::LocalizedText
  end

  class << self
    # Em desenvolvimento o arquivo é relido a cada pedido, para a edição do texto aparecer sem reiniciar.
    def entries
      return load_entries if Rails.application.config.enable_reloading

      @entries ||= load_entries
    end

    # As entradas mais próximas da pergunta, por palavras. Sem banco e sem serviço externo.
    def search(query, limit: 1)
      FaqRetriever.new(entries).search(query, limit: limit)
    end

    def confirmed(query)
      FaqRetriever.new(entries).confirmed(query)
    end

    private

    def load_entries
      Rails.application.config_for(:public_help).fetch(:entries).map do |item|
        Entry.new(question: item[:question], answer: item[:answer],
                  also_asked: Array(item[:also_asked]).map(&:to_s).freeze,
                  question_pt: item.fetch(:question_pt), answer_pt: item.fetch(:answer_pt),
                  audience: AUDIENCES.find { |audience| audience == item[:audience].to_s }).freeze
      end.freeze
    end
  end
end
