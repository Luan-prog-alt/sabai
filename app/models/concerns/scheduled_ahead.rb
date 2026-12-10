# Pedido de limpeza e vaga do mural só nascem para um horário futuro, no máximo 12 meses à frente.
module ScheduledAhead
  extend ActiveSupport::Concern

  included do
    validate :starts_within_scheduling_window, on: :create
  end

  def start_time_passed?
    starts_at.present? && starts_at <= ScheduleClock.now
  end

  private

  def starts_within_scheduling_window
    return if starts_at.blank?

    if start_time_passed?
      errors.add(:starts_at, "can't be in the past")
    elsif starts_at > ScheduleClock.latest
      errors.add(:starts_at, "can't be more than 12 months from now")
    end
  end
end
