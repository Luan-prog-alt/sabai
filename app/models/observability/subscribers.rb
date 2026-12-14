module Observability
  # Transforma os eventos do Rails em medições. Cada método engole a própria falha:
  # medir nunca pode quebrar a página nem o job.
  module Subscribers
    IGNORED_CONTROLLERS = %w[Rails::HealthController].freeze

    module_function

    def request(event)
      payload = event.payload
      return if IGNORED_CONTROLLERS.include?(payload[:controller])

      Collector.record(kind: :request, name: "#{payload[:controller]}##{payload[:action]}",
                       dimension: "#{status_of(payload) / 100}xx", duration_ms: event.duration)
      Flusher.flush_if_due
    rescue StandardError
      nil
    end

    def job(event)
      payload = event.payload
      Collector.record(kind: :job, name: payload[:job].class.name,
                       dimension: payload[:exception_object] ? "failed" : "ok", duration_ms: event.duration)
      Flusher.flush_if_due
    rescue StandardError
      nil
    end

    def assistant(event)
      payload = event.payload
      Collector.record(kind: :assistant, name: payload[:outcome], dimension: payload[:role])
      Collector.record(kind: :assistant_guard, name: payload[:guard_reason]) if payload[:guard_reason]
      Collector.record(kind: :assistant_retriever, name: payload[:retriever]) if payload[:retriever]
      # intent vem de uma lista fechada do AssistantRouter.
      Collector.record(kind: :assistant_intent, name: payload[:intent], dimension: payload[:role]) if payload[:intent]
      # gap é o título de uma entrada da ajuda ou um rótulo fixo, nunca o que a pessoa escreveu.
      Collector.record(kind: :assistant_gap, name: payload[:gap], dimension: payload[:role]) if payload[:gap]
      return unless payload[:outcome].to_s == "answered"

      Collector.record(kind: :assistant_reply, name: payload[:written] ? "written" : "entries")
    rescue StandardError
      nil
    end

    # Chat público da landing: o desfecho pelo perfil sugerido ("host", "cleaner" ou vazio). Sem texto do visitante.
    def visitor_chat(event)
      payload = event.payload
      Collector.record(kind: :visitor_chat, name: payload[:outcome], dimension: payload[:audience])
      Collector.record(kind: :visitor_chat_guard, name: payload[:guard_reason]) if payload[:guard_reason]
      Collector.record(kind: :visitor_chat_reply, name: "written") if payload[:written]
      Collector.record(kind: :visitor_chat_reply, name: "daily_cap") if payload[:capped]
    rescue StandardError
      nil
    end

    # Falha ou resposta descartada do provedor de IA: o caminho e o motivo (status, classe do erro ou rótulo fixo).
    def provider(event)
      payload = event.payload
      Collector.record(kind: :assistant_provider, name: "#{payload[:path]} #{payload[:reason]}")
    rescue StandardError
      nil
    end

    # Tudo o que passa por Rails.error: erros 500, falhas de job e os erros tratados com report/handle.
    def error(error, handled:, source: nil)
      Collector.record_error(error, handled: handled, source: source)
    rescue StandardError
      nil
    end

    # Uma exceção sai sem status: o Rails decide o código depois (404 para registro não achado, 500 no resto).
    # Sem status e sem exceção, foi o Devise que barrou quem não está logado: conta como 401, como no log.
    def status_of(payload)
      return payload[:status].to_i if payload[:status]

      payload[:exception] ? ActionDispatch::ExceptionWrapper.status_code_for_exception(payload[:exception].first) : 401
    end
  end
end
