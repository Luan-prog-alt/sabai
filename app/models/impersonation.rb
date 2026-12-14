# Um admin usando a conta de um host ou cleaner pelo painel de QA. A linha é o rastro: quem entrou,
# em qual conta, de quando até quando. Nunca é apagada pela aplicação.
class Impersonation < ApplicationRecord
  DURATION = 30.minutes
  # Depois do prazo, a volta ao admin ainda vale por este tempo; depois disso, só um novo login.
  RETURN_GRACE = 30.minutes

  # As duas pontas são obrigatórias ao entrar e ficam vazias se a conta for excluída depois.
  belongs_to :admin, class_name: "User", optional: true
  belongs_to :user, optional: true

  validate :admin_acts_on_another_profile, on: :create

  scope :open, -> { where(ended_at: nil) }
  scope :recent_first, -> { order(started_at: :desc, id: :desc) }

  def expires_at
    started_at + DURATION
  end

  def active?
    ended_at.nil? && expires_at.future?
  end

  # O fim registrado nunca passa do prazo, mesmo que a sessão só seja encerrada depois.
  def finish!
    update!(ended_at: [Time.current, expires_at].min) if ended_at.nil?
  end

  private

  def admin_acts_on_another_profile
    errors.add(:admin, "must be an admin") unless admin&.admin?
    errors.add(:user, "must be a host or a cleaner") if user.nil? || user.admin?
  end
end
