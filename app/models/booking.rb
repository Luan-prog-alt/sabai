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
  # Só limpeza confirmada ocupa a agenda do cleaner e do imóvel. Pedido pendente não reserva o
  # horário: até alguém aceitar, o host busca e pede, e o cleaner se candidata, sem bloqueio.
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
  has_one :review, dependent: :destroy

  include BookingTransitions

  enum :status, STATUSES, default: :pending

  validates :starts_at, :ends_at, :price, presence: true
  validates :price, numericality: { greater_than_or_equal_to: 0 }
  validate :ends_after_starts_at
  validate :starts_today_or_later, on: :create
  validate :host_and_cleaner_have_correct_roles
  validate :slot_is_available, if: :active_status?
  validate :cleaner_is_available, on: :create

  before_validation :copy_cleaner_price, on: :create
  after_create :create_default_tasks

  # agreed_price só vem do código (vaga do mural). Sem ele, vale o preço do cleaner.
  def self.request!(host:, cleaner:, property:, attributes:, agreed_price: nil)
    raise ActiveRecord::RecordNotFound unless property.user_id == host.id

    transaction do
      with_schedule_locks(property, cleaner) { create_booking(cleaner, property, attributes, agreed_price) }
    end
  end

  def host
    property.user
  end

  # A limpeza começa no dia marcado ou depois dele, nunca antes.
  def scheduled_day_reached?
    starts_at.to_date <= Time.zone.today
  end

  private

  def copy_cleaner_price
    self.price ||= cleaner.price_per_cleaning if cleaner
  end

  def ends_after_starts_at
    return if starts_at.blank? || ends_at.blank? || ends_at > starts_at

    errors.add(:ends_at, "must be after the start time")
  end

  # Vale o dia, não a hora: um pedido para hoje ainda é aceito.
  def starts_today_or_later
    return if starts_at.blank? || starts_at.to_date >= Time.zone.today

    errors.add(:starts_at, "can't be on a day that has already passed")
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

  def slot_is_available
    return if starts_at.blank? || ends_at.blank? || cleaner.blank? || property.blank?

    overlapping = self.class.where(status: CONFIRMED_STATUSES)
                      .where("starts_at < ? AND ends_at > ?", ends_at, starts_at)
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
    DEFAULT_TASKS.each { |description| tasks.create!(description: description) }
  end

  def self.with_schedule_locks(property, cleaner, &block)
    property.with_lock { cleaner.with_lock(&block) }
  end

  def self.create_booking(cleaner, property, attributes, agreed_price)
    allowed_attributes = attributes.to_h.symbolize_keys.slice(:starts_at, :ends_at, :note)
    create!(cleaner: cleaner, property: property, price: agreed_price, **allowed_attributes)
  end

  private_class_method :with_schedule_locks, :create_booking
end
