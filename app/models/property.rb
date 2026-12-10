class Property < ApplicationRecord
  include AreaLocated

  self.area_source = :neighborhood

  belongs_to :user, inverse_of: :properties
  has_many :bookings, dependent: :restrict_with_exception
  has_one_attached :photo

  validates :name, :address, :neighborhood, presence: true
  validates :bedrooms, :bathrooms, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  validate :owner_is_host
  validate :validate_photo, if: -> { attachment_changes["photo"].present? && photo.attached? }
  before_save :upload_photo

  private

  def owner_is_host
    errors.add(:user, "must have a host account") if user && !user.host?
  end

  def validate_photo
    upload = attachment_changes.fetch("photo").attachable
    content_type = upload.respond_to?(:tempfile) ? Marcel::MimeType.for(upload.tempfile) : photo.content_type
    errors.add(:photo, "must be a JPEG, PNG or WebP image") unless content_type.in?(%w[image/jpeg image/png image/webp])
    errors.add(:photo, "must be 5 MB or smaller") if photo.byte_size > 5.megabytes
  end

  def upload_photo
    change = attachment_changes["photo"]
    return unless change&.attachable.is_a?(ActionDispatch::Http::UploadedFile)

    # Upload before saving so a storage rejection cannot replace the current photo.
    change.upload
    self.photo = change.blob
  rescue ActiveStorage::IntegrityError
    errors.add(:photo, "could not be uploaded. Please try again.")
    throw :abort
  end
end
