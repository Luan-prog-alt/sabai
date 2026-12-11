# Um pedido de ajuda de um host ou cleaner para a plataforma: dúvida, falha, sugestão ou reclamação.
# Só quem abriu e os admins enxergam. A conversa do ticket fica em SupportTicketMessage.
class SupportTicket < ApplicationRecord
  CATEGORIES = %w[question failure suggestion complaint].index_with(&:itself).freeze
  STATUSES = %w[open answered closed].index_with(&:itself).freeze
  SUBJECT_LENGTH = 120

  class Closed < StandardError; end

  # O assunto é texto livre de quem abriu: fica fora de inspect e dos binds do log de SQL.
  self.filter_attributes += [:subject]

  belongs_to :user
  belongs_to :booking, optional: true
  has_many :messages, -> { order(:created_at, :id) }, class_name: "SupportTicketMessage",
                                                      dependent: :destroy, inverse_of: :support_ticket

  enum :category, CATEGORIES, validate: true
  enum :status, STATUSES, default: :open

  normalizes :subject, with: :squish.to_proc

  validates :subject, presence: true, length: { maximum: SUBJECT_LENGTH }
  validate :opened_by_host_or_cleaner, :booking_belongs_to_user, on: :create

  scope :recent_first, -> { order(updated_at: :desc, id: :desc) }

  # Abre o ticket já com a primeira mensagem: ou os dois são gravados, ou nenhum.
  def self.open_for(user, category:, subject:, body:, booking: nil)
    ticket = new(user: user, category: category, subject: subject, booking: booking)
    ticket.messages.build(author: user, body: body)
    ticket.save
    ticket
  end

  # Resposta do admin marca como respondido; resposta de quem abriu devolve para a fila.
  def reply!(author:, body:)
    with_lock do
      raise Closed, "This ticket is closed." if closed?

      message = messages.create!(author: author, body: body)
      update!(status: author.admin? ? :answered : :open)
      message
    end
  end

  def close!
    with_lock { closed? || update!(status: :closed) }
  end

  private

  def opened_by_host_or_cleaner
    errors.add(:base, "Only hosts and cleaners open support tickets.") unless user&.host? || user&.cleaner?
  end

  def booking_belongs_to_user
    return if booking.nil? || user.nil? || booking.participant?(user)

    errors.add(:booking, "is not one of your cleanings")
  end
end
