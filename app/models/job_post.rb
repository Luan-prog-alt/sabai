# Vaga publicada por um host no mural. Cleaners se candidatam com um preço
# e o host escolhe um; a escolha vira um booking já aceito.
# A vaga do host nasce aguardando o checkout (pagamento simulado) e só vai ao mural depois dele.
class JobPost < ApplicationRecord
  include ScheduledAhead

  class NotOpen < StandardError; end

  belongs_to :property
  belongs_to :booking, optional: true
  has_many :job_applications, dependent: :destroy

  enum :status, { awaiting_payment: "awaiting_payment", open: "open", filled: "filled", cancelled: "cancelled" },
       default: :open

  validates :starts_at, :ends_at, presence: true
  validates :suggested_price, numericality: { only_integer: true, greater_than: 0 }
  validate :window_fits_one_day
  validate :property_belongs_to_a_host
  validate :starts_after_guest_checkout, on: :create

  scope :upcoming, -> { where("job_posts.starts_at > ?", ScheduleClock.now) }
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
    open? && !start_time_passed?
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
      # Antes do booking: o aceite libera as outras candidaturas pendentes do cleaner nesse horário.
      application.update!(status: :accepted)
      booking = create_accepted_booking(application)
      reject_pending_applications(actor: host)
      update!(status: :filled, booking: booking)
      NotificationDispatcher.job_application_decision(application, "accepted", actor: host)
      booking
    end
  end

  # Checkout simulado: nenhum cartão é cobrado. Confirmar o valor publica a vaga no mural.
  def pay!
    with_lock do
      raise NotOpen, "This job is not waiting for payment" unless awaiting_payment?
      raise NotOpen, "The time for this job has already passed" if start_time_passed?

      update!(status: :open, paid_at: Time.current)
    end
  end

  # Começa no horário de checkout do hóspede ou depois, no fuso das datas da agenda.
  def guest_checkout_at
    property && starts_at && (starts_at.beginning_of_day + property.check_out_minute.minutes)
  end

  def cancel!(notify: true)
    with_lock do
      raise NotOpen, "This job is no longer open" unless open? || awaiting_payment?

      reject_pending_applications(actor: (host if notify), notify: notify)
      update!(status: :cancelled)
    end
  end

  private

  def ensure_can_hire!(application)
    raise NotOpen, "This job is no longer open" unless open?
    raise NotOpen, "The time for this job has already passed" if start_time_passed?
    return if application.job_post_id == id && application.pending?

    raise NotOpen, "This application is no longer pending"
  end

  def create_accepted_booking(application)
    booking = Booking.request_for_hire!(
      host: host, cleaner: application.cleaner, property: property,
      attributes: { starts_at: starts_at, ends_at: ends_at, note: note },
      agreed_price: application.proposed_price
    )
    booking.accept!(notify: false)
  end

  def reject_pending_applications(actor: nil, notify: true)
    job_applications.pending.find_each { |application| application.reject!(actor: actor, notify: notify) }
  end

  def window_fits_one_day
    return if starts_at.blank? || ends_at.blank?
    return if User.booking_window(starts_at, ends_at)

    errors.add(:ends_at, "must be after the start time, on the same day")
  end

  def starts_after_guest_checkout
    return if guest_checkout_at.nil? || starts_at >= guest_checkout_at

    errors.add(:starts_at, "must be at or after the guest checkout (#{guest_checkout_at.strftime('%-I:%M %p')})")
  end

  def property_belongs_to_a_host
    errors.add(:property, "must belong to a host account") if property && !property.user.host?
  end
end
