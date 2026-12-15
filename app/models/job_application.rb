# Candidatura de um cleaner a uma vaga do mural, com o preço que ele propõe.
class JobApplication < ApplicationRecord
  class NotPending < StandardError; end

  belongs_to :job_post
  belongs_to :cleaner, class_name: "User", inverse_of: :job_applications

  enum :status,
       { pending: "pending", accepted: "accepted", rejected: "rejected", withdrawn: "withdrawn" },
       default: :pending

  validates :proposed_price, numericality: { only_integer: true, greater_than: 0 }
  validates :cleaner_id, uniqueness: { scope: :job_post_id, message: "has already applied to this job" }
  validate :cleaner_has_a_cleaner_account
  validate :job_accepts_applications, if: :becoming_pending?
  validate :cleaner_has_complete_profile, if: :becoming_pending?
  validate :cleaner_is_free, if: :becoming_pending?

  # Quem paga pelo destaque aparece primeiro; depois, o menor preço.
  FEATURED_FIRST = Arel.sql("CASE users.payout_plan WHEN 'plus' THEN 0 ELSE 1 END")

  scope :ranked, -> { joins(:cleaner).order(FEATURED_FIRST, :proposed_price, :created_at) }

  # Cria a candidatura, ou reabre uma que o cleaner tinha retirado.
  def self.submit!(job_post:, cleaner:, proposed_price:, message: nil)
    transaction do
      job_post&.lock!
      application = find_or_initialize_by(job_post: job_post, cleaner: cleaner)
      if application.persisted? && !application.withdrawn?
        application.errors.add(:base, "You have already applied to this job")
        raise ActiveRecord::RecordInvalid, application
      end

      application.update!(status: :pending, proposed_price: proposed_price, message: message)
      NotificationDispatcher.job_application_submitted(application)
      application
    end
  end

  # O cleaner confirmou uma limpeza: as candidaturas pendentes dele a vagas abertas nesse horário
  # saem da fila, porque ele não pode mais ser contratado para elas.
  def self.release_overlapping!(cleaner:, starts_at:, ends_at:)
    pending.where(cleaner_id: cleaner.id).joins(:job_post).merge(JobPost.open)
           .where("job_posts.starts_at < ? AND job_posts.ends_at > ?", ends_at, starts_at)
           .find_each { |application| application.reject!(notify: false) }
  end

  def reject!(actor: nil, notify: true)
    with_lock do
      next unless pending?

      update!(status: :rejected)
      NotificationDispatcher.job_application_decision(self, "rejected", actor: actor || job_post.host) if notify
    end
  end

  def withdraw!
    with_lock do
      raise NotPending, "Only a pending application can be withdrawn" unless pending?

      update!(status: :withdrawn)
    end
  end

  private

  def becoming_pending?
    pending? && (new_record? || will_save_change_to_status?)
  end

  def cleaner_has_a_cleaner_account
    errors.add(:cleaner, "must have a cleaner account") if cleaner && !cleaner.cleaner?
  end

  def job_accepts_applications
    errors.add(:base, "This job is no longer open") if job_post && !job_post.accepting_applications?
  end

  def cleaner_has_complete_profile
    errors.add(:cleaner, "must have a complete professional profile") if cleaner && !cleaner.cleaner_profile_complete?
  end

  def cleaner_is_free
    return if job_post.blank? || cleaner.blank? || job_post.fits?(cleaner)

    errors.add(:base, "You are not available at this time")
  end
end
