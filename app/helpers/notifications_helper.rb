module NotificationsHelper
  EVENT_METADATA = {
    "booking_accepted" => { title: "Cleaning accepted", icon: "circle-check" },
    "booking_declined" => { title: "Cleaning declined", icon: "circle-xmark" },
    "booking_cancelled_by_cleaner" => { title: "Cleaning cancelled", icon: "ban" },
    "booking_started" => { title: "Cleaning started", icon: "play" },
    "booking_completed" => { title: "Cleaning completed", icon: "check-double" },
    "start_request_created" => { title: "Start approval requested", icon: "clock" },
    "job_application_submitted" => { title: "New job application", icon: "user-plus" },
    "booking_requested" => { title: "New cleaning request", icon: "calendar-plus" },
    "job_application_accepted" => { title: "Application accepted", icon: "circle-check" },
    "job_application_rejected" => { title: "Application not selected", icon: "circle-xmark" },
    "booking_cancelled_by_host" => { title: "Cleaning cancelled by host", icon: "ban" },
    "start_request_approved" => { title: "Start request approved", icon: "circle-check" },
    "start_request_declined" => { title: "Start request declined", icon: "circle-xmark" }
  }.freeze

  def notification_title(notification)
    EVENT_METADATA.fetch(notification.event_key).fetch(:title)
  end

  def notification_icon(notification)
    EVENT_METADATA.fetch(notification.event_key).fetch(:icon)
  end

  def notification_summary(notification)
    return "This item is no longer available." if notification.notifiable.nil?

    if current_user.host?
      host_notification_summary(notification)
    else
      cleaner_notification_summary(notification)
    end
  end

  private

  def host_notification_summary(notification)
    if (booking = notification.target_booking)
      "#{booking.property.name} · #{l(booking.starts_at, format: '%b %-d, %H:%M')}"
    elsif (job_post = notification.target_job_post)
      "#{job_post.property.name} · #{l(job_post.starts_at, format: '%b %-d, %H:%M')}"
    else
      "This item is no longer available."
    end
  end

  def cleaner_notification_summary(notification)
    if (booking = notification.target_booking)
      "#{cleaner_booking_destination(booking)} · #{l(booking.starts_at, format: '%b %-d, %H:%M')}"
    elsif (job_post = notification.target_job_post)
      "#{job_post.property.neighborhood} · #{l(job_post.starts_at, format: '%b %-d, %H:%M')}"
    else
      "This item is no longer available."
    end
  end
end
