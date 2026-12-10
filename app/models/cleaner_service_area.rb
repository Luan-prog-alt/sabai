class CleanerServiceArea < ApplicationRecord
  belongs_to :cleaner, class_name: "User", inverse_of: :cleaner_service_areas
  belongs_to :geographic_area, inverse_of: :cleaner_service_areas

  validates :geographic_area_id, uniqueness: { scope: :cleaner_id }
  validates :cleaner_id, uniqueness: { conditions: -> { where(primary: true) } }, if: :primary?
  validate :cleaner_has_cleaner_role

  private

  def cleaner_has_cleaner_role
    errors.add(:cleaner, "must have a cleaner account") if cleaner && !cleaner.cleaner?
  end
end
