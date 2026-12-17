class Booking < ApplicationRecord
  STATUSES = {
    pending: "pending",
    accepted: "accepted",
    declined: "declined",
    in_progress: "in_progress",
    completed: "completed",
    cancelled: "cancelled"
  }.freeze
  ACTIVE_STATUSES = %w[pending accepted in_progress].freeze
  # Only confirmed cleanings reserve the cleaner's and property's schedules.
  CONFIRMED_STATUSES = %w[accepted in_progress].freeze
  DEFAULT_TASKS = [
    "Prepare rooms",
    "Clean bathrooms",
    "Clean kitchen",
    "Final inspection"
  ].freeze

  class InvalidTransition < StandardError; end

  belongs_to :cleaner, class_name: "User", inverse_of: :cleaner_bookings
  belongs_to :property
  has_many :tasks, dependent: :destroy
  has_many :cleaning_start_requests, dependent: :destroy, inverse_of: :booking
  has_one :latest_cleaning_start_request, -> { order(id: :desc) }, class_name: "CleaningStartRequest"
  has_one :review, dependent: :destroy
  has_many :messages, class_name: "BookingMessage", dependent: :destroy

  include BookingCleaning
  include BookingTransitions
  include ScheduledAhead

  enum :status, STATUSES, default: :pending
  enum :completion_method, { manual: "manual", automatic: "automatic" }, prefix: :completed

  scope :due_for_completion, -> { where(status: CONFIRMED_STATUSES).where(ends_at: ..ScheduleClock.now) }
  scope :overlapping, ->(starts_at, ends_at) { where("starts_at < ? AND ends_at > ?", ends_at, starts_at) }

  validates :starts_at, :ends_at, :price, presence: true
  validates :price, numericality: { greater_than_or_equal_to: 0 }
  validate :ends_after_starts_at
  validate :host_and_cleaner_have_correct_roles
  validate :slot_is_available, if: :active_status?
  validate :cleaner_is_available, on: :create
  validate :cleaner_has_complete_profile, on: :create

  before_validation :copy_cleaner_price, on: :create
  after_create :create_default_tasks

  # Only internal callers can supply an agreed price from the job board.
  def self.request!(host:, cleaner:, property:, attributes:, agreed_price: nil)
    create_requested_booking!(host: host, cleaner: cleaner, property: property,
                              attributes: attributes, agreed_price: agreed_price) do |booking|
      NotificationDispatcher.booking_requested(booking, host: host)
    end
  end

  # Contratação pelo mural de vagas: usa o preço acordado e não envia notificação de pedido direto.
  def self.request_for_hire!(host:, cleaner:, property:, attributes:, agreed_price:)
    create_requested_booking!(host: host, cleaner: cleaner, property: property,
                              attributes: attributes, agreed_price: agreed_price)
  end

  def host
    property.user
  end

  def participant?(user)
    user.id == cleaner_id || user.id == property.user_id
  end

  # A conversa fecha junto com o serviço: concluído, cancelado ou recusado vira só leitura.
  def chat_open?
    active_status?
  end

  # The first start check prevents any attempt before the scheduled day.
  def scheduled_day_reached?
    starts_at.to_date <= ScheduleClock.today
  end

  def can_cancel?(actor: nil, now: ScheduleClock.now)
    return false if actor && !participant?(actor)

    (pending? || accepted?) && now <= cancellation_deadline(actor: actor)
  end

  def cancellation_deadline(actor: nil)
    starts_at - (cleaner_cancellation_policy?(actor) ? 5.minutes : 4.hours)
  end

  def cancellation_policy_message(actor: nil)
    key = cleaner_cancellation_policy?(actor) ? :cleaner_policy_message : :policy_message
    I18n.t(key, scope: "bookings.cancellation")
  end

  private

  def cleaner_cancellation_policy?(actor)
    !pending? && actor&.cleaner? && actor.id == cleaner_id
  end

  def copy_cleaner_price
    self.price ||= cleaner.price_per_cleaning if cleaner
  end

  def ends_after_starts_at
    return if starts_at.blank? || ends_at.blank? || ends_at > starts_at

    errors.add(:ends_at, "must be after the start time")
  end

  def host_and_cleaner_have_correct_roles
    errors.add(:property, "must belong to a host account") if property && !property.user.host?
    errors.add(:cleaner, "must have a cleaner account") if cleaner && !cleaner.cleaner?
  end

  def cleaner_is_available
    return if cleaner.blank? || starts_at.blank? || ends_at.blank?
    return if User.available_for(starts_at, ends_at).exists?(id: cleaner_id)

    errors.add(:cleaner, "is not available for this time")
  end

  def cleaner_has_complete_profile
    errors.add(:cleaner, "must have a complete professional profile") if cleaner && !cleaner.cleaner_profile_complete?
  end

  def slot_is_available
    return if starts_at.blank? || ends_at.blank? || cleaner.blank? || property.blank?

    overlapping = self.class.where(status: CONFIRMED_STATUSES).overlapping(starts_at, ends_at)
                      .where("cleaner_id = :cleaner_id OR property_id = :property_id",
                             cleaner_id: cleaner_id, property_id: property_id)
    overlapping = overlapping.where.not(id: id) if persisted?
    return unless overlapping.exists?

    errors.add(:base, "The cleaner or property already has a confirmed cleaning during this time")
  end

  def active_status?
    ACTIVE_STATUSES.include?(status)
  end

  def create_default_tasks
    property.checklist.each { |description| tasks.create!(description: description) }
  end

  def self.create_requested_booking!(host:, cleaner:, property:, attributes:, agreed_price:)
    raise ActiveRecord::RecordNotFound unless property.user_id == host.id

    transaction do
      with_schedule_locks(property, cleaner) do
        booking = create_booking(cleaner, property, attributes, agreed_price)
        yield booking if block_given?
        booking
      end
    end
  end

  def self.with_schedule_locks(property, cleaner, &block)
    property.with_lock { cleaner.with_lock(&block) }
  end

  def self.create_booking(cleaner, property, attributes, agreed_price)
    allowed_attributes = attributes.to_h.symbolize_keys.slice(:starts_at, :ends_at, :note)
    create!(cleaner: cleaner, property: property, price: agreed_price, **allowed_attributes)
  end

  private_class_method :create_requested_booking!, :with_schedule_locks, :create_booking
end
