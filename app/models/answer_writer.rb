# Escolhe, em uma chamada, quais trechos revisados da ajuda do perfil respondem à pergunta.
class AnswerWriter
  PATH = "/v1/chat/completions".freeze
  DEFAULT_MODEL = "gpt-5.4-mini".freeze
  READ_TIMEOUT = 8
  MAX_OUTPUT_TOKENS = 1500

  INSTRUCTIONS = AssistantEvidence::INSTRUCTIONS
  SCHEMA = { type: "object", additionalProperties: false, required: %w[answer_status sources],
             properties: AssistantEvidence::FIELDS }.freeze

  class << self
    def model
      ENV["OPENAI_CHAT_MODEL"].presence || DEFAULT_MODEL
    end

    def write(question, entries, supplemental: [])
      return if entries.empty?

      evidence = AssistantEvidence.new(entries, supplemental)
      body = OpenaiClient.request(PATH, payload(question, evidence), read_timeout: READ_TIMEOUT)
      return unless body

      fields = AssistantEvidence.fields(body)
      selection = evidence.select(fields) if fields.is_a?(Hash) && fields.keys.sort == SCHEMA[:required].sort
      selection || OpenaiClient.failed(PATH, "invalid_selection", pause: false)
    end

    private

    def payload(question, evidence)
      { model: model, max_completion_tokens: MAX_OUTPUT_TOKENS,
        response_format: { type: "json_schema", json_schema: { name: "help_selection", strict: true, schema: SCHEMA } },
        messages: [{ role: "system", content: INSTRUCTIONS },
                   { role: "user", content: { help: evidence.payload, question: question.first(AssistantQuestion::MAX_LENGTH) }.to_json }] }
    end
  end
end
