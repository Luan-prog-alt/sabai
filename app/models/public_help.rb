# O texto público que o chat da landing conhece, em config/public_help.yml. Não há tabela:
# o conteúdo muda por PR, com review. Nenhum dado de conta entra aqui.
class PublicHelp
  AUDIENCES = %w[host cleaner].freeze

  # audience: "host", "cleaner" ou nil quando a entrada fala com os dois.
  Entry = Struct.new(:question, :answer, :also_asked, :audience, keyword_init: true)

  class << self
    # Em desenvolvimento o arquivo é relido a cada pedido, para a edição do texto aparecer sem reiniciar.
    def entries
      return load_entries if Rails.application.config.enable_reloading

      @entries ||= load_entries
    end

    # As entradas mais próximas da pergunta, por palavras. Sem banco e sem serviço externo.
    def search(query, limit: 1)
      found = FaqRetriever.new(searchable.keys).search(query, limit: limit)
      found.map { |entry| searchable.fetch(entry) }
    end

    private

    def load_entries
      @searchable = nil
      Rails.application.config_for(:public_help).fetch(:entries).map do |item|
        Entry.new(question: item[:question], answer: item[:answer],
                  also_asked: Array(item[:also_asked]).map(&:to_s).freeze,
                  audience: AUDIENCES.find { |audience| audience == item[:audience].to_s }).freeze
      end.freeze
    end

    # A busca por palavras lê o título de cada entrada: aqui ele leva junto as formas em português.
    def searchable
      return build_searchable(entries) if Rails.application.config.enable_reloading

      @searchable ||= build_searchable(entries)
    end

    def build_searchable(list)
      list.to_h do |entry|
        [Faq::Entry.new(question: [entry.question, *entry.also_asked].join(" "), answer: entry.answer), entry]
      end
    end
  end
end
