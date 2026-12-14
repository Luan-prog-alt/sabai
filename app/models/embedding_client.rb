# Pede à OpenAI o vetor (embedding) de um texto, para a busca semântica do assistente.
# Qualquer falha devolve nil, e quem chama segue pela busca por palavras.
class EmbeddingClient
  PATH = "/v1/embeddings".freeze
  DEFAULT_MODEL = "text-embedding-3-small".freeze
  READ_TIMEOUT = 4
  MAX_TEXTS = 100

  class << self
    def configured?
      OpenaiClient.configured?
    end

    def model
      ENV["OPENAI_EMBEDDING_MODEL"].presence || DEFAULT_MODEL
    end

    # Um vetor por texto, na mesma ordem. nil se não há chave, se a OpenAI falhar ou se a resposta vier torta.
    def embed(texts)
      return nil unless texts.any? && texts.size <= MAX_TEXTS

      payload = { model: model, input: texts, dimensions: KnowledgeChunk::DIMENSIONS }
      body = OpenaiClient.request(PATH, payload, read_timeout: READ_TIMEOUT)
      return nil unless body

      vectors_from(body, texts.size) || OpenaiClient.failed(PATH, "invalid")
    end

    private

    # A resposta é dado de fora: só vale se trouxer um vetor de números, do tamanho certo, para cada texto.
    def vectors_from(body, expected)
      data = body["data"] if body.is_a?(Hash)
      return nil unless data.is_a?(Array) && data.size == expected && data.all?(Hash)

      vectors = data.sort_by { |item| item["index"].to_i }.map { |item| item["embedding"] }
      vectors if vectors.all? { |vector| valid_vector?(vector) }
    end

    def valid_vector?(vector)
      vector.is_a?(Array) && vector.size == KnowledgeChunk::DIMENSIONS && vector.all?(Numeric)
    end
  end
end
