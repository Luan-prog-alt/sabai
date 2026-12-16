module NotificationsHelper
  EVENT_METADATA = {
    "booking_accepted" => { title: "Cleaning accepted", icon: "circle-check", tone: :forest },
    "booking_declined" => { title: "Cleaning declined", icon: "circle-xmark", tone: :danger },
    "booking_cancelled_by_cleaner" => { title: "Cleaning cancelled", icon: "ban", tone: :danger },
    "booking_started" => { title: "Cleaning started", icon: "play", tone: :secondary },
    "booking_completed" => { title: "Cleaning completed", icon: "check-double", tone: :forest },
    "start_request_created" => { title: "Start approval requested", icon: "clock", tone: :amber },
    "job_application_submitted" => { title: "New job application", icon: "user-plus", tone: :forest },
    "booking_requested" => { title: "New cleaning request", icon: "calendar-plus", tone: :secondary },
    "job_application_accepted" => { title: "Application accepted", icon: "circle-check", tone: :forest },
    "job_application_rejected" => { title: "Application not selected", icon: "circle-xmark", tone: :danger },
    "booking_cancelled_by_host" => { title: "Cleaning cancelled by host", icon: "ban", tone: :danger },
    "start_request_approved" => { title: "Start request approved", icon: "circle-check", tone: :forest },
    "start_request_declined" => { title: "Start request declined", icon: "circle-xmark", tone: :danger }
  }.freeze

  def topbar_notifications_unread_count
    @topbar_notifications_unread_count ||=
      defined?(@unread_count) ? @unread_count : topbar_notifications_scope.unread.count
  end

  def topbar_notifications_badge(count)
    return if count <= 0

    count > 99 ? "99+" : count.to_s
  end

  def topbar_recent_notifications
    @topbar_recent_notifications ||= if defined?(@notifications)
                                       @notifications.first(Notification::DROPDOWN_LIMIT)
                                     else
                                       load_topbar_recent_notifications
                                     end
  end

  def notification_title(notification)
    EVENT_METADATA.fetch(notification.event_key)
    I18n.t("notifications.events.#{notification.event_key}")
  end

  def notification_icon(notification)
    EVENT_METADATA.fetch(notification.event_key).fetch(:icon)
  end

  def notification_tone(notification)
    EVENT_METADATA.fetch(notification.event_key).fetch(:tone)
  end

  def notification_relative_time(notification)
    I18n.t("notifications.relative_time", time: time_ago_in_words(notification.created_at))
  end

  def notification_summary(notification)
    return I18n.t("notifications.unavailable_item") if notification.notifiable.nil?

    if current_user.host?
      host_notification_summary(notification)
    else
      cleaner_notification_summary(notification)
    end
  end

  private

  def topbar_notifications_scope
    NotificationPolicy::Scope.new(current_user, Notification).resolve
  end

  def load_topbar_recent_notifications
    records = topbar_notifications_scope.recent_first.limit(Notification::DROPDOWN_LIMIT)
                                        .includes(:actor, :notifiable).to_a
    Notification.preload_notifiables(records)
    records
  end

  def host_notification_summary(notification)
    if (booking = notification.target_booking)
      "#{booking.property.name} · #{l(booking.starts_at, format: :day_month_time)}"
    elsif (job_post = notification.target_job_post)
      "#{job_post.property.name} · #{l(job_post.starts_at, format: :day_month_time)}"
    else
      I18n.t("notifications.unavailable_item")
    end
  end

  def cleaner_notification_summary(notification)
    if (booking = notification.target_booking)
      "#{cleaner_notification_location(booking.property)} · #{l(booking.starts_at, format: :day_month_time)}"
    elsif (job_post = notification.target_job_post)
      "#{cleaner_notification_location(job_post.property)} · #{l(job_post.starts_at, format: :day_month_time)}"
    else
      I18n.t("notifications.unavailable_item")
    end
  end

  # Notificações do topo aparecem em todas as telas do workspace: nunca exibir endereço preciso ao cleaner.
  def cleaner_notification_location(property)
    property.neighborhood.presence || I18n.t("notifications.scheduled_cleaning")
  end
end
