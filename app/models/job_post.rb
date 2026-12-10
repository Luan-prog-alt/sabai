# Vaga publicada por um host no mural. Cleaners se candidatam com um preço
# e o host escolhe um; a escolha vira um booking já aceito.
class JobPost < ApplicationRecord
  class NotOpen < StandardError; end

  belongs_to :property
  belongs_to :booking, optional: true
  has_many :job_applications, dependent: :destroy

  enum :status, { open: "open", filled: "filled", cancelled: "cancelled" }, default: :open

  validates :starts_at, :ends_at, presence: true
  validates :suggested_price, numericality: { only_integer: true, greater_than: 0 }
  validate :window_fits_one_day
  validate :starts_in_the_future, on: :create
  validate :property_belongs_to_a_host

  scope :upcoming, -> { where(starts_at: Time.current..) }
  scope :owned_by, ->(host) { joins(:property).where(properties: { user_id: host.id }) }
  scope :applied_by, ->(cleaner) { where(id: JobApplication.where(cleaner_id: cleaner.id).select(:job_post_id)) }

  # Vagas do bairro mais perto do cleaner primeiro, pela mesma distância arredondada que a tela mostra.
  # Sem distância conhecida, a vaga vai para o fim. No empate, vem antes a que começa antes.
  def self.nearest_first(job_posts, cleaner)
    job_posts.sort_by do |job_post|
      distance = job_post.property.distance_km_to(cleaner)
      [distance ? 0 : 1, distance || 0, job_post.starts_at]
    end
  end

  def host
    property.user
  end

  def accepting_applications?
    open? && starts_at.future?
  end

  # O cleaner tem disponibilidade no dia e nenhuma limpeza confirmada no horário.
  def fits?(cleaner)
    User.available_for(starts_at, ends_at).exists?(id: cleaner.id)
  end

  # O host escolhe um candidato: nasce o booking, pelo fluxo normal do model.
  def hire!(application)
    with_lock do
      application.lock!
      ensure_can_hire!(application)
      booking = create_accepted_booking(application)
      close_with!(application, booking)
      booking
    end
  end

  def cancel!
    with_lock do
      raise NotOpen, "This job is no longer open" unless open?

      reject_pending_applications
      update!(status: :cancelled)
    end
  end

  private

  def ensure_can_hire!(application)
    raise NotOpen, "This job is no longer open" unless open?
    return if application.job_post_id == id && application.pending?

    raise NotOpen, "This application is no longer pending"
  end

  def create_accepted_booking(application)
    booking = Booking.request!(
      host: host, cleaner: application.cleaner, property: property,
      attributes: { starts_at: starts_at, ends_at: ends_at, note: note },
      agreed_price: application.proposed_price
    )
    booking.accept!
  end

  def close_with!(application, booking)
    application.update!(status: :accepted)
    reject_pending_applications
    update!(status: :filled, booking: booking)
  end

  def reject_pending_applications
    job_applications.pending.find_each { |application| application.update!(status: :rejected) }
  end

  def window_fits_one_day
    return if starts_at.blank? || ends_at.blank?
    return if User.booking_window(starts_at, ends_at)

    errors.add(:ends_at, "must be after the start time, on the same day")
  end

  def starts_in_the_future
    errors.add(:starts_at, "must be in the future") if starts_at.present? && !starts_at.future?
  end

  def property_belongs_to_a_host
    errors.add(:property, "must belong to a host account") if property && !property.user.host?
  end
end
