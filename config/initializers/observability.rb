# Observabilidade dentro da aplicação: os eventos do Rails viram contagens agregadas (metric_rollups)
# e grupos de erro (error_groups), vistos em /admin/observability. Nenhum serviço externo.
# Os blocos e o assinante de erros resolvem as classes na hora do evento, para acompanhar o
# recarregamento em desenvolvimento.
error_subscriber = Object.new
def error_subscriber.report(error, handled:, source: nil, **)
  Observability::Subscribers.error(error, handled: handled, source: source)
end
Rails.error.subscribe(error_subscriber)

ActiveSupport::Notifications.subscribe("process_action.action_controller") do |event|
  Observability::Subscribers.request(event)
end
ActiveSupport::Notifications.subscribe("perform.active_job") { |event| Observability::Subscribers.job(event) }
ActiveSupport::Notifications.subscribe("answer.assistant") { |event| Observability::Subscribers.assistant(event) }
ActiveSupport::Notifications.subscribe("answer.visitor_chat") do |event|
  Observability::Subscribers.visitor_chat(event)
end
ActiveSupport::Notifications.subscribe("failure.assistant") { |event| Observability::Subscribers.provider(event) }

# O que ainda está na memória é gravado quando o processo termina (deploy, reinício do dyno).
at_exit { Observability::Flusher.flush! if Observability::Flusher.automatic }
