# Notificação persistida para host ou cleaner. Nunca armazena endereço, complemento ou código de acesso:
# texto, privacidade e rota de destino são resolvidos na leitura a partir de event_key e notifiable.
class Notification < ApplicationRecord
  RECENT_LIMIT = 20
  DROPDOWN_LIMIT = 5

  HOST_EVENTS = %w[
    booking_accepted
    booking_declined
    booking_cancelled_by_cleaner
    booking_started
    booking_completed
    start_request_created
    job_application_submitted
  ].freeze

  CLEANER_EVENTS = %w[
    booking_requested
    job_application_accepted
    job_application_rejected
    booking_cancelled_by_host
    start_request_approved
    start_request_declined
  ].freeze

  EVENT_KEYS = (HOST_EVENTS + CLEANER_EVENTS).freeze

  EVENT_NOTIFIABLE_TYPES = {
    "booking_accepted" => "Booking",
    "booking_declined" => "Booking",
    "booking_cancelled_by_cleaner" => "Booking",
    "booking_started" => "Booking",
    "booking_completed" => "Booking",
    "start_request_created" => "CleaningStartRequest",
    "job_application_submitted" => "JobApplication",
    "booking_requested" => "Booking",
    "job_application_accepted" => "JobApplication",
    "job_application_rejected" => "JobApplication",
    "booking_cancelled_by_host" => "Booking",
    "start_request_approved" => "CleaningStartRequest",
    "start_request_declined" => "CleaningStartRequest"
  }.freeze

  NOTIFIABLE_TYPES = EVENT_NOTIFIABLE_TYPES.values.uniq.freeze

  belongs_to :recipient, class_name: "User", inverse_of: :notifications
  belongs_to :actor, class_name: "User", optional: true
  # O registro referenciado pode ser removido no futuro; a notificação continua legível e marcável como lida.
  belongs_to :notifiable, polymorphic: true, optional: true

  scope :unread, -> { where(read_at: nil) }
  scope :recent_first, -> { order(created_at: :desc, id: :desc) }

  validates :event_key, presence: true, inclusion: { in: EVENT_KEYS }
  validates :notifiable_type, presence: true, inclusion: { in: NOTIFIABLE_TYPES }
  validates :notifiable_id, presence: true
  validates :notifiable, presence: true, on: :create
  validates :dedup_key, uniqueness: { scope: :recipient_id }, allow_nil: true
  validate :recipient_matches_event_role
  validate :actor_differs_from_recipient
  validate :notifiable_type_matches_event

  def self.notify!(recipient:, event_key:, notifiable:, actor: nil, dedup_key: nil)
    return nil if recipient.nil? || recipient.admin?
    return nil if actor.present? && recipient.id == actor.id

    key = event_key.to_s
    normalized_dedup = dedup_key.presence
    return find_or_create_deduplicated!(recipient, actor, notifiable, key, normalized_dedup) if normalized_dedup

    create!(recipient: recipient, actor: actor, notifiable: notifiable, event_key: key)
  end

  def self.mark_all_as_read!(at: Time.current)
    unread.update_all(read_at: at, updated_at: at)
  end

  def self.preload_notifiables(notifications)
    [
      [Booking, %i[property cleaner]],
      [CleaningStartRequest, { booking: %i[property cleaner] }],
      [JobApplication, [:cleaner, { job_post: %i[property booking] }]]
    ].each do |klass, associations|
      records = notifications.filter_map { |item| item.notifiable if item.notifiable.is_a?(klass) }
      ActiveRecord::Associations::Preloader.new(records: records, associations: associations).call if records.any?
    end
  end

  def self.find_or_create_deduplicated!(recipient, actor, notifiable, event_key, dedup_key)
    existing = find_by(recipient: recipient, dedup_key: dedup_key)
    return existing if existing

    transaction(requires_new: true) do
      create!(recipient: recipient, actor: actor, notifiable: notifiable, event_key: event_key, dedup_key: dedup_key)
    end
  rescue ActiveRecord::RecordNotUnique
    find_by!(recipient: recipient, dedup_key: dedup_key)
  end
  private_class_method :find_or_create_deduplicated!

  def read?
    read_at.present?
  end

  def unread?
    read_at.nil?
  end

  def mark_as_read!(at: Time.current)
    return self if read?

    update!(read_at: at)
    self
  end

  def target_booking
    return notifiable if notifiable.is_a?(Booking)
    return notifiable.booking if notifiable.is_a?(CleaningStartRequest)
    return notifiable.job_post&.booking if notifiable.is_a?(JobApplication) && event_key == "job_application_accepted"

    nil
  end

  def target_job_post
    notifiable.job_post if notifiable.is_a?(JobApplication)
  end

  private

  def recipient_matches_event_role
    return if recipient.blank? || event_key.blank?

    if HOST_EVENTS.include?(event_key) && !recipient.host?
      errors.add(:recipient, "must be a host for this notification")
    elsif CLEANER_EVENTS.include?(event_key) && !recipient.cleaner?
      errors.add(:recipient, "must be a cleaner for this notification")
    end
  end

  def actor_differs_from_recipient
    return if actor_id.blank? || recipient_id.blank?

    errors.add(:actor, "cannot be the same user as recipient") if actor_id == recipient_id
  end

  def notifiable_type_matches_event
    expected = EVENT_NOTIFIABLE_TYPES[event_key]
    return if expected.blank? || notifiable_type.blank? || notifiable_type == expected

    errors.add(:notifiable_type, "must be #{expected} for #{event_key}")
  end
end
