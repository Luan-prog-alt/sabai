require "net/http"

# O único ponto da aplicação que fala com a OpenAI. Quem usa: EmbeddingClient (vetores) e AnswerWriter (texto).
# Recebe só texto da ajuda e uma pergunta que já passou pelo AssistantGuard, sem identificador de usuário.
# Qualquer falha devolve nil, e o assistente segue sem a OpenAI.
class OpenaiClient
  HOST = "api.openai.com".freeze
  # A página espera por estas chamadas. Medido de uma máquina no Brasil, perto de 1,4 s cada, quase tudo na conexão.
  OPEN_TIMEOUT = 3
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

    # O corpo da resposta já lido como JSON, ou nil se não há chave, se há uma pausa ou se a chamada falhou.
    def request(path, payload, read_timeout:)
      return nil unless configured? && !paused?

      status, body = post(path, payload, read_timeout)
      status == 200 ? JSON.parse(body) : failed(path, "status=#{status}")
    rescue StandardError => e
      failed(path, e.class.name)
    end

    # O log leva só o caminho e o status ou a classe do erro. Nunca a mensagem, o corpo ou o texto enviado.
    def failed(path, reason)
      @paused_until = now + PAUSE_AFTER_FAILURE
      Rails.logger.warn("assistant.openai failed: #{path} #{reason}")
      nil
    end

    private

    def now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def api_key
      ENV.fetch("OPENAI_API_KEY", nil)
    end

    def post(path, payload, read_timeout)
      request = Net::HTTP::Post.new(path, "Content-Type" => "application/json",
                                          "Authorization" => "Bearer #{api_key}")
      request.body = payload.to_json
      response = Net::HTTP.start(HOST, 443, use_ssl: true, open_timeout: OPEN_TIMEOUT,
                                            read_timeout: read_timeout) { |http| http.request(request) }
      [response.code.to_i, response.body]
    end
  end
end
