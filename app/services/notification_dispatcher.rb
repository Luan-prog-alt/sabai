# Centraliza os 13 disparos de notificações de domínio com chaves de deduplicação determinísticas.
module NotificationDispatcher
  module_function

  def booking_requested(booking, host:)
    Notification.notify!(
      recipient: booking.cleaner,
      actor: host,
      notifiable: booking,
      event_key: "booking_requested",
      dedup_key: "booking:#{booking.id}:requested"
    )
  end

  def booking_host_event(booking, action)
    Notification.notify!(
      recipient: booking.host,
      actor: booking.cleaner,
      notifiable: booking,
      event_key: "booking_#{action}",
      dedup_key: "booking:#{booking.id}:#{action}"
    )
  end

  def booking_cancelled(booking, actor:)
    return unless actor

    if actor.id == booking.cleaner_id
      booking_host_event(booking, "cancelled_by_cleaner")
    elsif actor.id == booking.host.id
      Notification.notify!(
        recipient: booking.cleaner,
        actor: actor,
        notifiable: booking,
        event_key: "booking_cancelled_by_host",
        dedup_key: "booking:#{booking.id}:cancelled_by_host"
      )
    end
  end

  def booking_completed(booking, manual:)
    Notification.notify!(
      recipient: booking.host,
      actor: (booking.cleaner if manual),
      notifiable: booking,
      event_key: "booking_completed",
      dedup_key: "booking:#{booking.id}:completed"
    )
  end

  def start_request_event(request, action)
    booking = request.booking
    host_recipient = action.to_s == "created"
    Notification.notify!(
      recipient: host_recipient ? booking.host : booking.cleaner,
      actor: host_recipient ? booking.cleaner : booking.host,
      notifiable: request,
      event_key: "start_request_#{action}",
      dedup_key: "start_request:#{request.id}:#{action}"
    )
  end

  def job_application_submitted(application)
    host = application.job_post.host
    occurrence = Notification.where(
      recipient: host,
      notifiable: application,
      event_key: "job_application_submitted"
    ).count + 1
    Notification.notify!(
      recipient: host,
      actor: application.cleaner,
      notifiable: application,
      event_key: "job_application_submitted",
      dedup_key: "job_application:#{application.id}:submitted:#{occurrence}"
    )
  end

  def job_application_decision(application, action, actor:)
    Notification.notify!(
      recipient: application.cleaner,
      actor: actor,
      notifiable: application,
      event_key: "job_application_#{action}",
      dedup_key: "job_application:#{application.id}:#{action}"
    )
  end
end
