module BookingTransitions
  def accept!
    self.class.transaction do
      transition_with_schedule_lock!("accepted", from: "pending") do
        ensure_start_time_ahead!
        available = User.available_for(starts_at, ends_at, exclude_booking_id: id).exists?(id: cleaner_id)
        raise Booking::InvalidTransition, "The cleaner is no longer available for this time" unless available
      end
      release_competing_requests
    end
    self
  end

  def decline!
    transition_to!("declined", from: "pending")
  end

  def start!
    ensure_scheduled_day_reached!
    transition_to!("in_progress", from: "accepted", started_at: Time.current)
  end

  def complete!
    with_lock do
      if tasks.where(done: false).exists?
        raise Booking::InvalidTransition, "All checklist tasks must be completed first"
      end

      transition_to!("completed", from: "in_progress", completed_at: Time.current)
    end
  end

  def cancel!
    with_lock do
      ensure_transition!("cancelled", from: %w[pending accepted])
      update!(status: "cancelled")
    end
  end

  private

  def transition_with_schedule_lock!(target, from:)
    self.class.transaction do
      property.with_lock do
        cleaner.with_lock do
          apply_transition(target, from) do
            yield if block_given?
          end
        end
      end
    end
    self
  end

  def apply_transition(target, from)
    lock!
    ensure_transition!(target, from: from)
    yield
    update!(status: target)
  end

  def transition_to!(target, from:, **attributes)
    with_lock do
      ensure_transition!(target, from: from)
      update!(**attributes, status: target)
    end
    self
  end

  # Quem confirma primeiro fica com o horário. Os outros pedidos pendentes do mesmo horário saem
  # da fila na mesma transação: os do mesmo cleaner são recusados e os do mesmo imóvel, cancelados.
  # As candidaturas pendentes do cleaner a vagas nesse horário também saem.
  def release_competing_requests
    competing = self.class.pending.where.not(id: id).where("starts_at < ? AND ends_at > ?", ends_at, starts_at)
    competing.where(cleaner_id: cleaner_id).find_each(&:decline!)
    competing.where(property_id: property_id).find_each(&:cancel!)
    JobApplication.release_overlapping!(cleaner: cleaner, starts_at: starts_at, ends_at: ends_at)
  end

  def ensure_start_time_ahead!
    return unless start_time_passed?

    raise Booking::InvalidTransition, "The time for this cleaning has already passed, so it can no longer be accepted"
  end

  def ensure_scheduled_day_reached!
    return if !accepted? || scheduled_day_reached?

    day = I18n.l(starts_at.to_date, format: :long)
    raise Booking::InvalidTransition, "This cleaning is scheduled for #{day} and cannot be started before that day"
  end

  def ensure_transition!(target, from:)
    return if Array(from).include?(status)

    raise Booking::InvalidTransition, "Cannot change booking from #{status} to #{target}"
  end
end
