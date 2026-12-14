# O que o chat da landing lembra de um visitante, guardado no cookie de sessão (cifrado e assinado):
# quantas mensagens já mandou e para que perfil as perguntas apontaram. Nenhum texto é guardado.
# O limite serve à experiência (na última mensagem vem o convite ao cadastro). Quem apaga o cookie
# recomeça: o que protege o custo é o VisitorBudget.
class VisitorChatSession
  KEY = "visitor_chat".freeze
  LIMIT = 5

  def initialize(session)
    @session = session
    stored = session[KEY]
    stored = {} unless stored.is_a?(Hash)
    @count = stored["count"].to_i.clamp(0, LIMIT)
    @votes = PublicHelp::AUDIENCES.index_with { |audience| stored[audience].to_i.clamp(0, LIMIT) }
    @latest = PublicHelp::AUDIENCES.find { |audience| audience == stored["latest"] }
  end

  attr_reader :count

  def remaining
    LIMIT - count
  end

  def finished?
    remaining.zero?
  end

  # Conta uma mensagem e o perfil para o qual ela apontou, se apontou.
  def record(audience)
    @count += 1
    if @votes.key?(audience)
      @votes[audience] += 1
      @latest = audience
    end
    @session[KEY] = { "count" => @count, "latest" => @latest }.merge(@votes).compact
  end

  # O perfil mais citado nas mensagens; no empate, o mais recente. nil quando nada apontou para um perfil.
  def audience
    top = @votes.values.max
    return nil if top.zero?

    leaders = @votes.select { |_, votes| votes == top }.keys
    leaders.one? ? leaders.first : @latest
  end
end
