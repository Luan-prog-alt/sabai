class Task < ApplicationRecord
  belongs_to :booking

  # O host acompanha o checklist ao vivo: a tela dele recarrega por morph.
  after_update_commit -> { booking.broadcast_lifecycle_change }, if: :saved_change_to_done?

  validates :description, presence: true

  def complete!
    booking.with_lock do
      now = Time.current
      unless booking.in_progress? && !booking.cleaning_ended?(now: ScheduleClock.now(at: now))
        raise Booking::InvalidTransition, "Checklist can only be completed during a cleaning"
      end

      update!(done: true, completed_at: now) unless reload.done?
    end
  end
end
