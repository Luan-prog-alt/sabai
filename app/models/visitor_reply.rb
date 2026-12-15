# Seleciona trechos da ajuda e o perfil do visitante, sem acesso a dados de conta.
class VisitorReply
  PATH = AnswerWriter::PATH
  PAUSE_KEY = "visitor".freeze
  READ_TIMEOUT = 8
  MAX_OUTPUT_TOKENS = 1000
  KNOWLEDGE_LIMIT = 3
  AUDIENCES = (PublicHelp::AUDIENCES + %w[unknown]).freeze
  Reply = Data.define(:selection, :audience)

  INSTRUCTIONS = <<~TEXT.squish.freeze
    You help visitors of the public Sabai home page who have no account.
    #{AssistantEvidence::INSTRUCTIONS}
    Set audience to host when the visitor seems to manage a rental and want it cleaned,
    cleaner when the visitor seems to want cleaning work, and unknown otherwise.
  TEXT
  HOME_TWO_INSTRUCTIONS = <<~TEXT.squish.freeze
    For home-2, prefer a passage that shows a benefit for the visitor's role when it answers the question.
    The page adds the invitation to create an account from its own approved copy.
  TEXT

  SCHEMA = {
    type: "object", additionalProperties: false, required: %w[answer_status sources audience],
    properties: AssistantEvidence::FIELDS.merge(audience: { type: "string", enum: AUDIENCES })
  }.freeze

  class << self
    def write(question, primary:, surface: :home)
      evidence = evidence_for(question, primary, surface)
      body = OpenaiClient.request(PATH, payload(question, evidence, surface),
                                  read_timeout: READ_TIMEOUT, pause_key: PAUSE_KEY)
      return unless body

      checked(body, evidence) || OpenaiClient.failed(PATH, "visitor_invalid_selection", pause: false)
    rescue StandardError => e
      OpenaiClient.failed(PATH, "visitor_#{e.class.name}", pause: false)
    end

    private

    def evidence_for(question, primary, surface)
      public_help = PublicHelp.entries
      return AssistantEvidence.new(primary, public_help) unless surface == :home_two

      related = knowledge(question).uniq(&:question)
      public_titles = public_help.to_set(&:question)
      related = related.reject { |entry| public_titles.include?(entry.question) }
      limit = public_help.length + (Faq::ROLES.length * KNOWLEDGE_LIMIT)
      AssistantEvidence.new(primary + related, public_help, limit: limit)
    end

    # A home-2 usa só entradas da ajuda de cada perfil, com busca por palavras quando a semântica não encontra.
    def knowledge(question)
      Faq::ROLES.flat_map do |role|
        KnowledgeIndex.search(role, question, limit: KNOWLEDGE_LIMIT).presence ||
          FaqRetriever.search(role, question, limit: KNOWLEDGE_LIMIT)
      end
    end

    def checked(body, evidence)
      fields = AssistantEvidence.fields(body)
      return unless fields.is_a?(Hash) && fields.keys.sort == SCHEMA[:required].sort
      return unless AUDIENCES.include?(fields["audience"])

      selection = evidence.select(fields)
      Reply.new(selection: selection, audience: fields["audience"].presence_in(PublicHelp::AUDIENCES)) if selection
    end

    def payload(question, evidence, surface)
      instructions = surface == :home_two ? "#{INSTRUCTIONS} #{HOME_TWO_INSTRUCTIONS}" : INSTRUCTIONS
      { model: AnswerWriter.model, max_completion_tokens: MAX_OUTPUT_TOKENS,
        response_format: { type: "json_schema", json_schema: { name: "visitor_reply", strict: true, schema: SCHEMA } },
        messages: [{ role: "system", content: instructions },
                   { role: "user", content: { help: evidence.payload, question: question.first(VisitorQuestion::MAX_LENGTH) }.to_json }] }
    end
  end
end
