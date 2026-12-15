module BookingCleaning
  extend ActiveSupport::Concern

  included do
    after_save_commit :schedule_automatic_completion, if: -> { saved_change_to_status?(to: "accepted") }
    after_save_commit :broadcast_lifecycle_change, if: -> { saved_change_to_status? }
  end

  def cleaning_ended?(now: ScheduleClock.now)
    now >= ends_at
  end

  def cleaning_window_closed?(now: ScheduleClock.now)
    Booking::CONFIRMED_STATUSES.include?(status) && cleaning_ended?(now: now)
  end

  def cleaning_scheduled?(now: ScheduleClock.now)
    Booking::CONFIRMED_STATUSES.include?(status) && !cleaning_ended?(now: now)
  end

  def start_availability(now: ScheduleClock.now)
    return :unavailable unless accepted?
    return :before_scheduled_day if now.to_date < starts_at.to_date
    return :unavailable if cleaning_ended?(now: now) || now.to_date != starts_at.to_date
    return :waiting if latest_cleaning_start_request&.pending?

    start_tolerance_window.cover?(now) ? :immediate : :approval_required
  end

  def start_tolerance_window
    (starts_at - 10.minutes)..(starts_at + 30.minutes)
  end

  def approve_start_request!(request_id)
    with_lock do
      now = Time.current
      ensure_start_allowed!(ScheduleClock.now(at: now))
      request = resolve_start_request!(request_id, "approved", now)
      begin_cleaning!(now)
      NotificationDispatcher.start_request_event(request, "approved")
      self
    end
  end

  def decline_start_request!(request_id)
    with_lock do
      now = Time.current
      ensure_start_allowed!(ScheduleClock.now(at: now))
      request = resolve_start_request!(request_id, "declined", now)
      NotificationDispatcher.start_request_event(request, "declined")
      request
    end
  end

  def complete_automatically!
    with_lock do
      now = Time.current
      next false unless cleaning_window_closed?(now: ScheduleClock.now(at: now))

      record_completion!("automatic", ScheduleClock.instant(ends_at), now)
      true
    end
  end

  def broadcast_lifecycle_change
    Rails.error.handle do
      [host, cleaner].each do |participant|
        Turbo::StreamsChannel.broadcast_refresh_to(participant, :booking_lifecycle)
      end
    end
  end

  private

  def ensure_start_allowed!(scheduled_now)
    ensure_scheduled_day_reached!
    ensure_transition!("in_progress", from: "accepted")
    ensure_cleaning_not_ended!(scheduled_now)
    return if scheduled_now.to_date == starts_at.to_date

    raise Booking::InvalidTransition, "Cleaning can only be started on the scheduled day."
  end

  def ensure_no_pending_start_request!
    return unless cleaning_start_requests.pending.exists?

    raise Booking::InvalidTransition, "Waiting for host approval"
  end

  def schedule_automatic_completion
    CompleteBookingJob.set(wait_until: ScheduleClock.instant(ends_at)).perform_later(id)
  rescue SolidQueue::Job::EnqueueError => e
    Rails.error.report(e, handled: true)
  end

  def begin_cleaning!(now, notify: false)
    update!(status: "in_progress", started_at: now)
    NotificationDispatcher.booking_host_event(self, "started") if notify
    self
  end

  def ensure_cleaning_not_ended!(scheduled_now)
    raise Booking::InvalidTransition, "The scheduled cleaning time has ended." if cleaning_ended?(now: scheduled_now)
  end

  def resolve_start_request!(request_id, status, now)
    request = cleaning_start_requests.find(request_id)
    raise Booking::InvalidTransition, "This cleaning start request has already been resolved." unless request.pending?

    request.tap { |record| record.update!(status: status, resolved_at: now) }
  end

  def record_completion!(method, completed_at, resolved_at)
    update!(status: "completed", completion_method: method, completed_at: completed_at)
    expire_start_requests!(resolved_at)
    NotificationDispatcher.booking_completed(self, manual: method == "manual")
  end

  def expire_start_requests!(now)
    cleaning_start_requests.pending.update_all(status: "expired", resolved_at: now, updated_at: now)
  end
end
