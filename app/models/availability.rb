class Availability < ApplicationRecord
  belongs_to :user, inverse_of: :availabilities

  validates :wday, inclusion: { in: 0..6 }
  validates :wday, uniqueness: { scope: :user_id }
  validates :starts_at, :ends_at, presence: true
  validate :ends_after_starts_at
  validate :user_is_cleaner

  private

  def ends_after_starts_at
    return if starts_at.blank? || ends_at.blank? || ends_at > starts_at

    errors.add(:ends_at, "must be after the start time")
  end

  def user_is_cleaner
    errors.add(:user, "must have a cleaner account") if user && !user.cleaner?
  end
end
