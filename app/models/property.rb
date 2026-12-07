class Property < ApplicationRecord
  belongs_to :user, inverse_of: :properties
  has_many :bookings, dependent: :restrict_with_exception

  validates :name, :address, :neighborhood, presence: true
  validates :bedrooms, :bathrooms, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  validate :owner_is_host

  private

  def owner_is_host
    errors.add(:user, "must have a host account") if user && !user.host?
  end
end
