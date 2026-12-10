class CleaningStartRequest < ApplicationRecord
  belongs_to :booking, inverse_of: :cleaning_start_requests

  enum :status, %w[pending approved declined expired].index_with(&:itself), default: :pending

  validates :requested_at, presence: true

  after_create_commit -> { booking.broadcast_lifecycle_change }
  after_update_commit -> { booking.broadcast_lifecycle_change }, if: :declined?
end
