# Central de notificações de host e cleaner.
# Toda consulta parte de policy_scope(Notification); redirecionamentos usam somente rotas internas validadas.
class NotificationsController < ApplicationController
  before_action :require_host_or_cleaner

  def index
    authorize Notification, :index?
    scope = policy_scope(Notification)
    @unread_count = scope.unread.count
    @notifications = scope.recent_first.limit(Notification::RECENT_LIMIT).includes(:actor, :notifiable).to_a
    preload_notifiables(@notifications)
  end

  def read
    notification = policy_scope(Notification).find(params[:id])
    authorize notification, :read?
    notification.mark_as_read!

    destination = params[:open].present? ? notification_destination(notification) : notifications_path
    redirect_to destination, status: :see_other
  end

  def read_all
    authorize Notification, :read_all?
    policy_scope(Notification).mark_all_as_read!
    redirect_to notifications_path, status: :see_other
  end

  private

  def require_host_or_cleaner
    return if current_user.host? || current_user.cleaner?

    redirect_to root_path, alert: "You are not authorized to access this page."
  end

  def preload_notifiables(notifications)
    preload_group(notifications, Booking, %i[property cleaner])
    preload_group(notifications, CleaningStartRequest, booking: %i[property cleaner])
    preload_group(notifications, JobApplication, [:cleaner, { job_post: %i[property booking] }])
  end

  def preload_group(notifications, klass, associations)
    records = notifications.filter_map { |item| item.notifiable if item.notifiable.is_a?(klass) }
    return if records.empty?

    ActiveRecord::Associations::Preloader.new(records: records, associations: associations).call
  end

  def notification_destination(notification)
    return host_destination(notification) if current_user.host?

    cleaner_destination(notification)
  end

  def host_destination(notification)
    if notification.event_key == "job_application_submitted"
      job_post = notification.target_job_post
      return host_job_post_path(job_post) if job_post&.property&.user_id == current_user.id

      return host_job_posts_path
    end

    booking = notification.target_booking
    return host_booking_path(booking) if booking&.property&.user_id == current_user.id

    host_bookings_path
  end

  def cleaner_destination(notification)
    booking = notification.target_booking
    return cleaner_booking_path(booking) if booking&.cleaner_id == current_user.id

    if %w[job_application_accepted job_application_rejected].include?(notification.event_key)
      job_post = notification.target_job_post
      return cleaner_job_path(job_post) if job_post

      return cleaner_jobs_path
    end

    cleaner_bookings_path
  end
end
