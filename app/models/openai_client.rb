require "net/http"

# O único ponto da aplicação que fala com a OpenAI. Quem usa: EmbeddingClient (vetores) e AnswerWriter (texto).
# Recebe só texto da ajuda e uma pergunta que já passou pelo AssistantGuard, sem identificador de usuário.
# Qualquer falha devolve nil, e o assistente segue sem a OpenAI.
class OpenaiClient
  HOST = "api.openai.com".freeze
  # A página espera por estas chamadas. Medido de uma máquina no Brasil, perto de 1,4 s cada, quase tudo na conexão.
  OPEN_TIMEOUT = 3
  # Depois de uma falha do serviço, aquele caminho fica de lado por este tempo: uma queda custa uma
  # página lenta por minuto em cada processo, e não uma por pergunta. A pausa é por caminho, para uma
  # falha na redação não desligar a busca semântica.
  PAUSE_AFTER_FAILURE = 60
  # Erros do próprio pedido (modelo inexistente, parâmetro recusado, conteúdo recusado) não são queda:
  # vão para o log, mas não pausam, senão uma pergunta sozinha desligaria o assistente para todos.
  REQUEST_ERRORS = [400, 404, 422].freeze

  # Desligado nos testes, para uma chave no .env local nunca gerar chamada real. Os testes ligam à mão.
  mattr_accessor :enabled, default: !Rails.env.test?

  class << self
    def configured?
      enabled && api_key.present?
    end

    # Sem caminho, responde se algum está em pausa.
    def paused?(path = nil)
      until_by_path = @paused_until || {}
      (path ? until_by_path.slice(path) : until_by_path).values.any? { |moment| now < moment }
    end

    def resume!
      @paused_until = {}
    end

    # O corpo da resposta já lido como JSON, ou nil se não há chave, se há uma pausa ou se a chamada falhou.
    # pause_key separa usos que dividem o mesmo caminho HTTP (a rota e a redação), para a falha de um
    # não desligar o outro.
    def request(path, payload, read_timeout:, pause_key: path)
      return nil unless configured? && !paused?(pause_key)

      status, body = post(path, payload, read_timeout)
      return JSON.parse(body) if status == 200

      failed(path, "status=#{status}", pause: REQUEST_ERRORS.exclude?(status), pause_key: pause_key)
    rescue StandardError => e
      failed(path, e.class.name, pause_key: pause_key)
    end

    # O log leva só o caminho e o status, o motivo ou a classe do erro. Nunca a mensagem, o corpo ou o texto enviado.
    def failed(path, reason, pause: true, pause_key: path)
      (@paused_until ||= {})[pause_key] = now + PAUSE_AFTER_FAILURE if pause
      Rails.logger.warn("assistant.openai failed: #{path} #{reason}")
      ActiveSupport::Notifications.instrument("failure.assistant", path: path, reason: reason)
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
