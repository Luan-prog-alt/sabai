module Observability
  # O que a página de saúde do admin mostra, lido das linhas agregadas. Só contagens e nomes de código.
  class HealthReport
    WINDOWS = { "1h" => 1.hour, "24h" => 1.day, "7d" => 7.days }.freeze
    DEFAULT_WINDOW = "24h".freeze
    SERVER_ERROR_RATE = 0.05
    MIN_REQUESTS = 50
    LIMIT = 8

    Row = Data.define(:name, :count, :failed, :average_ms, :max_ms)

    attr_reader :window

    def initialize(window = nil)
      @window = WINDOWS.key?(window) ? window : DEFAULT_WINDOW
    end

    def since
      @since ||= WINDOWS.fetch(window).ago
    end

    def requests_count
      by_status.values.sum
    end

    def server_errors_count
      by_status.fetch("5xx", 0)
    end

    def server_error_rate
      requests_count.zero? ? 0.0 : server_errors_count.fdiv(requests_count)
    end

    def average_request_ms
      average(rollups.of(:request))
    end

    def slowest_requests
      rows(:request, failed: "5xx").sort_by { |row| -row.average_ms }.first(LIMIT)
    end

    def jobs
      rows(:job, failed: "failed").sort_by(&:name)
    end

    def assistant_outcomes
      rollups.of(:assistant).group(:name).sum(:count)
    end

    def assistant_blocks
      rollups.of(:assistant_guard).group(:name).sum(:count)
    end

    # O que as pessoas pediram sobre a própria conta, por intenção: [[intenção, perguntas]].
    def assistant_intents
      rollups.of(:assistant_intent).group(:name).sum(:count).sort_by { |name, count| [-count, name] }
    end

    # Como as respostas foram achadas: "semantic" (pelo sentido) ou "keyword" (por palavras).
    def assistant_retrievers
      rollups.of(:assistant_retriever).group(:name).sum(:count)
    end

    # Das perguntas respondidas, quantas tiveram texto redigido pelo LLM ("written") e quantas só as entradas.
    def assistant_replies
      rollups.of(:assistant_reply).group(:name).sum(:count)
    end

    # Onde a ajuda não respondeu, pela entrada mais próxima e pelo perfil: [título, perfil, perguntas].
    # É a lista do que vale escrever ou melhorar. Dois perfis podem ter entradas com o mesmo título.
    def assistant_gaps
      rollups.of(:assistant_gap).group(:name, :dimension).sum(:count)
             .map { |(name, role), count| [name, role, count] }
             .sort_by { |name, role, count| [-count, name, role] }.first(LIMIT)
    end

    # Chat público da landing: mensagens por desfecho e por perfil sugerido, chamadas ao LLM no período e
    # respostas que ficaram sem redação por causa do teto diário.
    def visitor_chat
      asked = rollups.of(:visitor_chat)
      { outcomes: asked.group(:name).sum(:count),
        audiences: asked.where.not(dimension: "").group(:dimension).sum(:count),
        llm_calls: rollups.of(VisitorBudget::KIND).sum(:count),
        capped: rollups.of(:visitor_chat_reply).where(name: "daily_cap").sum(:count) }
    end

    def assistant_provider_failures
      rollups.of(:assistant_provider).group(:name).sum(:count).sort_by { |name, count| [-count, name] }
    end

    def errors
      @errors ||= ErrorGroup.since(since).recent_first.limit(20).to_a
    end

    # Fila do Solid Queue, lida na hora. Fica de fora quando as tabelas da fila não estão neste banco.
    def queue
      return @queue if defined?(@queue)

      @queue = { ready: SolidQueue::ReadyExecution.count, failed: SolidQueue::FailedExecution.count }
    rescue ActiveRecord::StatementInvalid, NameError
      @queue = nil
    end

    def alerts
      [
        (server_error_alert if requests_count >= MIN_REQUESTS && server_error_rate > SERVER_ERROR_RATE),
        ("#{queue[:failed]} failed job(s) are waiting in the queue." if queue && queue[:failed].positive?),
        ("#{unhandled} unhandled error group(s) in this period." if unhandled.positive?),
        (stale_help_alert if stale_help.any?)
      ].compact
    end

    private

    def rollups
      MetricRollup.since(since)
    end

    def by_status
      @by_status ||= rollups.of(:request).group(:dimension).sum(:count)
    end

    def average(scope)
      count, sum = scope.pick(Arel.sql("COALESCE(SUM(count), 0)"), Arel.sql("COALESCE(SUM(sum_ms), 0)"))
      count.to_i.zero? ? 0 : (sum.to_f / count).round
    end

    def rows(kind, failed:)
      totals = rollups.of(kind).group(:name).pluck(:name, Arel.sql("SUM(count)"), Arel.sql("SUM(sum_ms)"),
                                                   Arel.sql("MAX(max_ms)"))
      failures = rollups.of(kind).where(dimension: failed).group(:name).sum(:count)
      totals.map do |name, count, sum, max|
        Row.new(name: name, count: count.to_i, failed: failures.fetch(name, 0), average_ms: (sum.to_f / count).round,
                max_ms: max.to_i)
      end
    end

    def unhandled
      errors.count { |error| !error.handled }
    end

    # Com a chave configurada, a ajuda mudou e os vetores não acompanharam: a busca pelo sentido está desligada.
    def stale_help
      @stale_help ||= KnowledgeIndex.stale_roles
    rescue StandardError
      @stale_help = []
    end

    def stale_help_alert
      "The help vectors are out of date for #{stale_help.to_sentence}: the assistant is searching by words only. " \
        "Run bin/rails knowledge:reindex."
    end

    def server_error_alert
      "#{(server_error_rate * 100).round(1)}% of requests failed with a server error."
    end
  end
end
