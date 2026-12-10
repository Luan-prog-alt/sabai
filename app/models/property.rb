class Property < ApplicationRecord
  include AreaLocated

  self.area_source = :neighborhood

  STRUCTURED_ADDRESS_FIELDS = %i[country_code postal_code state city street street_number].freeze
  GEOGRAPHIC_FIELDS = %i[country_code state city neighborhood].freeze

  attribute :use_structured_address, :boolean, default: false

  belongs_to :user, inverse_of: :properties
  belongs_to :geographic_area, optional: true, inverse_of: :properties
  has_many :bookings, dependent: :restrict_with_exception
  has_one_attached :photo

  normalizes :country_code, with: ->(value) { value.strip.upcase.presence }
  normalizes :state, with: ->(value) { value.squish.presence }
  normalizes :city, :street, :street_number, :address_complement, with: ->(value) { value.squish.presence }
  normalizes :postal_code, with: ->(value) { value.strip.presence }

  before_validation :normalize_brazilian_address, if: :brazilian_address?
  before_validation :clear_stale_geographic_area
  before_validation :format_structured_address, if: :use_structured_address?

  validates :name, :address, :neighborhood, presence: true
  validates(*STRUCTURED_ADDRESS_FIELDS, presence: true, if: -> { use_structured_address? || structured_address? })
  validates :country_code, format: { with: /\A[A-Z]{2}\z/ }, allow_nil: true
  validates :postal_code, format: { with: /\A[0-9]{8}\z/ }, if: :brazilian_address?
  validates :state, inclusion: { in: GeographicArea::BRAZILIAN_STATES }, if: :brazilian_address?
  validates :bedrooms, :bathrooms, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  validate :owner_is_host
  validate :geographic_area_matches_address
  validate :validate_photo, if: -> { attachment_changes["photo"].present? && photo.attached? }
  before_save :upload_photo
  before_save :associate_structured_area, if: :use_structured_address?

  def structured_address?
    STRUCTURED_ADDRESS_FIELDS.any? { |field| self[field].present? } || address_complement.present?
  end

  def display_address
    structured_address? ? address : [address, neighborhood].join(", ")
  end

  private

  def format_structured_address
    return unless STRUCTURED_ADDRESS_FIELDS.all? { |field| self[field].present? } && neighborhood.present?

    self.address = ["#{street}, #{street_number}", address_complement, neighborhood,
                    "#{city} - #{state}", postal_code, country_code].compact_blank.join(", ")
  end

  def associate_structured_area
    location = GEOGRAPHIC_FIELDS.index_with { |field| self[field] }
    self.geographic_area = GeographicArea.resolve!(**location)
  end

  def area_context_changed?
    geographic_location_changed?
  end

  def geographic_location_changed?
    GEOGRAPHIC_FIELDS.any? do |field|
      previous = GeographicArea.normalize_component(attribute_in_database(field))
      previous != GeographicArea.normalize_component(self[field])
    end
  end

  def brazilian_address?
    country_code == "BR"
  end

  def normalize_brazilian_address
    self.state = state&.upcase
    self.postal_code = postal_code.delete("-") if postal_code&.match?(/\A[0-9]{5}-[0-9]{3}\z/)
  end

  def clear_stale_geographic_area
    return unless geographic_area_id_in_database && !will_save_change_to_geographic_area_id?
    return unless geographic_location_changed?

    self.geographic_area = nil unless matching_geographic_area?
  end

  def geographic_area_matches_address
    return if geographic_area.nil? || matching_geographic_area?

    errors.add(:geographic_area, "must match the property's location")
  end

  def matching_geographic_area?
    geographic_area&.matches_location?(country_code: country_code, state: state, city: city, neighborhood: neighborhood)
  end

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
