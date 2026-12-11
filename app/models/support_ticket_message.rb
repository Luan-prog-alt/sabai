class SupportTicketMessage < ApplicationRecord
  MAX_LENGTH = 2000

  # O texto não aparece em inspect nem nos binds do log de SQL.
  self.filter_attributes += [:body]

  belongs_to :support_ticket, inverse_of: :messages, touch: true
  belongs_to :author, class_name: "User"

  normalizes :body, with: :strip.to_proc

  validates :body, presence: { message: "Describe what you need before sending." },
                   length: { maximum: MAX_LENGTH, message: "Messages can have up to #{MAX_LENGTH} characters." }
  validate :author_takes_part, on: :create

  def from_support?
    author.admin?
  end

  private

  def author_takes_part
    return if author.nil? || support_ticket.nil? || author.admin? || author.id == support_ticket.user_id

    errors.add(:base, "Only the person who opened the ticket and the Sabai team can write here.")
  end
end
