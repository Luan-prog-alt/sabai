require "net/http"

# Pede à OpenAI o vetor (embedding) de um texto. É o único ponto do assistente que fala com fora.
# Recebe só texto da ajuda ou uma pergunta que já passou pelo AssistantGuard, sem nenhum
# identificador de usuário. Qualquer falha devolve nil, e quem chama segue pela busca por palavras.
class EmbeddingClient
  ENDPOINT = URI("https://api.openai.com/v1/embeddings")
  DEFAULT_MODEL = "text-embedding-3-small".freeze
  # A página espera por esta chamada: melhor cair na busca por palavras do que deixar a pessoa esperando.
  # Medido de uma máquina no Brasil, cada chamada leva perto de 1,4 s, quase tudo na conexão.
  OPEN_TIMEOUT = 3
  READ_TIMEOUT = 4
  MAX_TEXTS = 100
  # Depois de uma falha, a OpenAI fica de lado por este tempo: uma queda custa uma página lenta
  # por minuto em cada processo, e não uma por pergunta.
  PAUSE_AFTER_FAILURE = 60

  # Desligado nos testes, para uma chave no .env local nunca gerar chamada real. Os testes ligam à mão.
  mattr_accessor :enabled, default: !Rails.env.test?

  class << self
    def configured?
      enabled && api_key.present?
    end

    def paused?
      @paused_until.present? && now < @paused_until
    end

    def resume!
      @paused_until = nil
    end

    def model
      ENV["OPENAI_EMBEDDING_MODEL"].presence || DEFAULT_MODEL
    end

    # Um vetor por texto, na mesma ordem. nil se não há chave, se a OpenAI falhar ou se a resposta vier torta.
    def embed(texts)
      return nil unless configured? && !paused? && texts.any? && texts.size <= MAX_TEXTS

      status, body = post(model: model, input: texts, dimensions: KnowledgeChunk::DIMENSIONS)
      vectors = vectors_from(body, texts.size) if status == 200
      vectors || failed("status=#{status}")
    rescue StandardError => e
      failed(e.class.name)
    end

    private

    # O log leva só o status ou a classe do erro. Nunca a mensagem, o corpo da resposta ou o texto enviado.
    def failed(reason)
      @paused_until = now + PAUSE_AFTER_FAILURE
      Rails.logger.warn("assistant.embedding failed: #{reason}")
      nil
    end

    def now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def api_key
      ENV.fetch("OPENAI_API_KEY", nil)
    end

    def post(payload)
      request = Net::HTTP::Post.new(ENDPOINT, "Content-Type" => "application/json",
                                              "Authorization" => "Bearer #{api_key}")
      request.body = payload.to_json
      response = Net::HTTP.start(ENDPOINT.host, ENDPOINT.port, use_ssl: true, open_timeout: OPEN_TIMEOUT,
                                                               read_timeout: READ_TIMEOUT) do |http|
        http.request(request)
      end
      [response.code.to_i, response.body]
    end

    # A resposta é dado de fora: só vale se trouxer um vetor de números, do tamanho certo, para cada texto.
    def vectors_from(body, expected)
      data = JSON.parse(body)
      data = data["data"] if data.is_a?(Hash)
      return nil unless data.is_a?(Array) && data.size == expected && data.all?(Hash)

      vectors = data.sort_by { |item| item["index"].to_i }.map { |item| item["embedding"] }
      vectors if vectors.all? { |vector| valid_vector?(vector) }
    end

    def valid_vector?(vector)
      vector.is_a?(Array) && vector.size == KnowledgeChunk::DIMENSIONS && vector.all?(Numeric)
    end
  end
end
