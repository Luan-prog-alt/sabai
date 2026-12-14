# Uma linha por intervalo de 5 minutos, tipo, nome e dimensão. Gravada por Observability::Flusher.
class MetricRollup < ApplicationRecord
  KEY = %i[bucket_at kind name dimension].freeze
  ADD_UP = Arel.sql(
    "count = metric_rollups.count + EXCLUDED.count, sum_ms = metric_rollups.sum_ms + EXCLUDED.sum_ms, " \
    "max_ms = GREATEST(metric_rollups.max_ms, EXCLUDED.max_ms), " \
    "slow_count = metric_rollups.slow_count + EXCLUDED.slow_count"
  )

  scope :since, ->(time) { where(bucket_at: time..) }
  scope :of, ->(kind) { where(kind: kind.to_s) }

  # Soma na linha que já existe: dois processos gravando o mesmo intervalo não se sobrescrevem.
  def self.add_up(rows)
    # Sempre na mesma ordem, para dois processos não travarem um ao outro nas mesmas linhas.
    ordered = rows.sort_by { |row| row.values_at(*KEY).map(&:to_s) }
    upsert_all(ordered, unique_by: KEY, on_duplicate: ADD_UP) if ordered.any?
  end
end
