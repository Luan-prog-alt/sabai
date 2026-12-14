# Um erro que aconteceu uma ou mais vezes no mesmo lugar do código. Sem a mensagem e sem parâmetros.
class ErrorGroup < ApplicationRecord
  ADD_UP = Arel.sql(
    "occurrences = error_groups.occurrences + EXCLUDED.occurrences, " \
    "last_seen_at = GREATEST(error_groups.last_seen_at, EXCLUDED.last_seen_at), handled = EXCLUDED.handled"
  )

  scope :since, ->(time) { where(last_seen_at: time..) }
  scope :recent_first, -> { order(last_seen_at: :desc, id: :desc) }

  def self.add_up(rows)
    ordered = rows.sort_by { |row| row[:fingerprint] }
    upsert_all(ordered, unique_by: :fingerprint, on_duplicate: ADD_UP) if ordered.any?
  end
end
