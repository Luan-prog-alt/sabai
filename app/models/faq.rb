# As perguntas frequentes ficam em config/faq.yml, separadas por perfil. Não há tabela:
# o conteúdo muda por PR, com review, como o resto do texto do produto.
class Faq
  Entry = Struct.new(:question, :answer, keyword_init: true)

  ROLES = %w[host cleaner].freeze

  def self.for(role)
    return [] unless ROLES.include?(role.to_s)

    entries.fetch(role.to_s)
  end

  # Em desenvolvimento o arquivo é relido a cada pedido, para a edição do texto aparecer sem reiniciar.
  def self.entries
    return load_entries if Rails.application.config.enable_reloading

    @entries ||= load_entries
  end

  def self.load_entries
    Rails.application.config_for(:faq).stringify_keys.slice(*ROLES).transform_values do |items|
      items.map { |item| Entry.new(question: item[:question], answer: item[:answer]).freeze }.freeze
    end.freeze
  end
end
