# Uma mensagem da conversa de um booking. A conversa é o conjunto das mensagens daquele booking:
# booking novo, conversa nova. Só o host do imóvel e o cleaner do booking escrevem.
class BookingMessage < ApplicationRecord
  MAX_LENGTH = 1000
  RECENT_LIMIT = 200

  # O texto não aparece em inspect nem nos binds do log de SQL.
  self.filter_attributes += [:body]

  belongs_to :booking
  belongs_to :sender, class_name: "User"

  normalizes :body, with: :strip.to_proc

  validates :body, presence: { message: "Write a message before sending." },
                   length: { maximum: MAX_LENGTH, message: "Messages can have up to #{MAX_LENGTH} characters." }
  validate :sender_takes_part, :conversation_is_open, :keeps_contact_on_platform, on: :create

  after_create_commit :ask_participants_to_refresh

  scope :chronological, -> { order(:created_at, :id) }

  def self.recent
    where(id: order(created_at: :desc, id: :desc).limit(RECENT_LIMIT).select(:id)).chronological
  end

  def sent_by?(user)
    sender_id == user.id
  end

  private

  # O aviso não leva texto: cada participante busca a conversa de novo, já autorizado.
  def ask_participants_to_refresh
    Rails.error.handle do
      [booking.host, booking.cleaner].each do |participant|
        Turbo::StreamsChannel.broadcast_refresh_to(participant, booking, :messages)
      end
    end
  end

  def sender_takes_part
    return if booking.nil? || sender.nil? || booking.participant?(sender)

    errors.add(:base, "Only the host and the cleaner of this cleaning can write here.")
  end

  def conversation_is_open
    return if booking.nil?

    # As mudanças de status travam a linha do booking. Travar aqui também garante que ninguém
    # escreve numa conversa que acabou de ser arquivada por outro pedido.
    booking.lock! if booking.persisted?
    return if booking.chat_open?

    errors.add(:base, "This conversation is archived.")
  end

  def keeps_contact_on_platform
    reason = ContactFilter.reason_for(body)
    return unless reason

    errors.add(:base, "Messages can't include #{ContactFilter.label_for(reason)}. Keep the conversation on Sabai.")
  end
end
