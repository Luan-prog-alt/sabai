module Observability
  # O que o painel de QA lê das linhas agregadas: visitas por página e perfil, ações com falha ou
  # lentidão e o mapa de calor por dia e hora. Só contagens e nomes de código.
  class TrafficReport
    ROLES = Subscribers::PAGE_VIEW_ROLES
    MEASURES = { "requests" => "Requests", "errors" => "Server errors", "slow" => "Slow responses" }.freeze
    DEFAULT_MEASURE = "requests".freeze
    HEAT_DAYS = 7
    HEAT_LEVELS = 4
    LIMIT = 25

    Action = Data.define(:name, :count, :server_errors, :client_errors, :slow, :average_ms)
    PageRow = Data.define(:name, :by_role, :total)
    Heatmap = Data.define(:days, :cells, :max) do
      def value(day, hour) = cells.fetch([day, hour], 0)

      # De 0 (nada) a HEAT_LEVELS, em relação à célula mais alta.
      def level(day, hour)
        max.zero? ? 0 : (value(day, hour).fdiv(max) * HEAT_LEVELS).ceil
      end
    end

    attr_reader :window, :measure

    def initialize(window = nil, measure = nil)
      @window = HealthReport::WINDOWS.key?(window) ? window : HealthReport::DEFAULT_WINDOW
      @measure = MEASURES.key?(measure) ? measure : DEFAULT_MEASURE
    end

    def since
      @since ||= HealthReport::WINDOWS.fetch(window).ago
    end

    # Visitas por perfil no período: { "visitor" => 12, "host" => 30, "cleaner" => 8 }.
    def page_view_totals
      counts = page_view_counts.each_with_object(Hash.new(0)) { |((_, role), count), sums| sums[role] += count }
      ROLES.index_with { |role| counts[role] }
    end

    def page_views
      @page_views ||= page_view_rows.sort_by { |row| [-row.total, row.name] }.first(LIMIT)
    end

    # Onde procurar falha: ações com erro do servidor ou resposta lenta, as piores primeiro.
    # Erro 4xx aparece na linha mas não ordena: login pedido e formulário inválido também são 4xx.
    def faults
      @faults ||= action_rows.select { |row| row.server_errors.positive? || row.slow.positive? }
                             .sort_by { |row| [-row.server_errors, -row.slow, row.name] }.first(LIMIT)
    end

    # Os últimos sete dias por dia e hora, no fuso da agenda. Sempre sete dias: é o que fica guardado.
    def heatmap
      zone = Rails.configuration.x.schedule_time_zone
      today = Time.current.in_time_zone(zone).to_date
      days = ((today - (HEAT_DAYS - 1))..today).to_a
      cells = heat_scope(days.first.in_time_zone(zone)).each_with_object(Hash.new(0)) do |(hour, count), sums|
        local = hour.in_time_zone(zone)
        sums[[local.to_date, local.hour]] += count.to_i
      end
      Heatmap.new(days: days, cells: cells, max: cells.values.max.to_i)
    end

    private

    def page_view_rows
      page_view_counts.group_by { |(name, _), _| name }.map do |name, entries|
        by_role = entries.to_h { |(_, role), count| [role, count] }
        PageRow.new(name: name, by_role: by_role, total: by_role.values.sum)
      end
    end

    def requests
      MetricRollup.since(since).of(:request)
    end

    def page_view_counts
      @page_view_counts ||= MetricRollup.since(since).of(:page_view).where(dimension: ROLES)
                                        .group(:name, :dimension).sum(:count)
    end

    def action_rows
      by_status = requests.group(:name, :dimension).sum(:count)
      requests.group(:name).pluck(:name, Arel.sql("SUM(count)"), Arel.sql("SUM(sum_ms)"),
                                  Arel.sql("SUM(slow_count)")).map do |name, count, sum, slow|
        Action.new(name: name, count: count.to_i, server_errors: by_status.fetch([name, "5xx"], 0),
                   client_errors: by_status.fetch([name, "4xx"], 0), slow: slow.to_i,
                   average_ms: (sum.to_f / count).round)
      end
    end

    def heat_scope(start)
      scope = MetricRollup.since(start).of(:request)
      scope = scope.where(dimension: "5xx") if measure == "errors"
      scope.group(Arel.sql("date_trunc('hour', bucket_at)")).sum(measure == "slow" ? :slow_count : :count)
    end
  end
end
