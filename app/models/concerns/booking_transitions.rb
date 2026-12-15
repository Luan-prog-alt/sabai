module BookingTransitions
  CANCELLATION_POLICY_MESSAGE =
    "Bookings can only be cancelled at least 4 hours before the scheduled cleaning time.".freeze

  def accept!(notify: true)
    self.class.transaction do
      accept_with_schedule_lock! do
        ensure_start_time_ahead!
        available = User.available_for(starts_at, ends_at, exclude_booking_id: id).exists?(id: cleaner_id)
        raise Booking::InvalidTransition, "The cleaner is no longer available for this time" unless available
      end
      release_competing_requests
      NotificationDispatcher.booking_host_event(self, "accepted") if notify
    end
    self
  end

  def decline!(notify: true)
    with_lock do
      ensure_transition!("declined", from: "pending")
      update!(status: "declined")
      NotificationDispatcher.booking_host_event(self, "declined") if notify
    end
    self
  end

  def start!
    with_lock do
      now = Time.current
      scheduled_now = ScheduleClock.now(at: now)
      ensure_start_allowed!(scheduled_now)
      ensure_no_pending_start_request!
      next begin_cleaning!(now, notify: true) if start_tolerance_window.cover?(scheduled_now)

      request = cleaning_start_requests.create!(requested_at: now)
      NotificationDispatcher.start_request_event(request, "created")
      request
    end
  end

  def complete!
    with_lock do
      now = Time.current
      ensure_checklist_complete!
      ensure_transition!("completed", from: "in_progress")
      ensure_cleaning_not_ended!(ScheduleClock.now(at: now))
      record_completion!("manual", now, now)
    end
    self
  end

  def cancel!(actor: nil)
    with_lock do
      ensure_transition!("cancelled", from: %w[pending accepted])
      now = Time.current
      raise Booking::InvalidTransition, CANCELLATION_POLICY_MESSAGE unless can_cancel?(now: ScheduleClock.now(at: now))

      apply_cancellation!(now)
      NotificationDispatcher.booking_cancelled(self, actor: actor)
    end
  end

  protected

  def release_competing_request!(accepted_cleaner_id)
    with_lock do
      next unless pending?

      cleaner_id == accepted_cleaner_id ? update!(status: "declined") : apply_cancellation!(Time.current)
    end
  end

  private

  def ensure_checklist_complete!
    raise Booking::InvalidTransition, "All checklist tasks must be completed first" if tasks.where(done: false).exists?
  end

  def apply_cancellation!(now)
    update!(status: "cancelled")
    expire_start_requests!(now)
  end

  def accept_with_schedule_lock!
    property.with_lock do
      cleaner.with_lock do
        lock!
        ensure_transition!("accepted", from: "pending")
        yield
        update!(status: "accepted")
      end
    end
  end

  # The first confirmation takes the slot. Release overlapping requests in the same transaction.
  def release_competing_requests
    competing = self.class.pending.where.not(id: id).where("starts_at < ? AND ends_at > ?", ends_at, starts_at)
    competing.where(cleaner_id: cleaner_id).or(competing.where(property_id: property_id)).find_each do |booking|
      booking.release_competing_request!(cleaner_id)
    end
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
