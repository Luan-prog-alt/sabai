class Review < ApplicationRecord
  belongs_to :booking

  validates :rating, inclusion: { in: 1..5 }
  validates :booking_id, uniqueness: true
end
