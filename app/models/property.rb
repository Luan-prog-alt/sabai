class Property < ApplicationRecord
  include AreaLocated

  self.area_source = :neighborhood

  STRUCTURED_ADDRESS_FIELDS = %i[country_code postal_code state city street street_number].freeze
  GEOGRAPHIC_FIELDS = %i[country_code state city neighborhood].freeze
  STREET_NUMBER_PATTERN = %r{\A(?:[0-9]+[A-Za-z0-9/-]*|s/n)\z}i
  SENSITIVE_ADDRESS_TERMS = %w[
    ap apt apto apartamento unit suite ste bloco bl sala sl casa cs lote lt quadra qd
    andar cobertura cob fundos frente sobreloja loja lj box garagem portaria
    condominio condomínio edificio edifício torre quarto flat room floor fl bldg building
  ].freeze
  SENSITIVE_ADDRESS_PATTERN = /\b(?:#{SENSITIVE_ADDRESS_TERMS.join('|')})\b|#/i
  LEADING_NUMBER_STREET = /\A[0-9]+[A-Za-z]?\s+[[:alpha:]][[:alpha:].'’ -]*\z/
  TRAILING_NUMBER_STREET = %r{\A[[:alpha:]][[:alpha:].'’ -]+(?:\s+(?:[0-9]+[A-Za-z]?|s/n))?\z}i
  PHOTO_CONTENT_TYPES = %w[image/jpeg image/png image/webp].freeze
  MAX_PHOTOS = 10
  MAX_CHECKLIST_ITEMS = 20
  CHECKLIST_ITEM_LENGTH = 120

  attribute :use_structured_address, :boolean, default: false

  belongs_to :user, inverse_of: :properties
  belongs_to :geographic_area, optional: true, inverse_of: :properties
  has_many :bookings, dependent: :restrict_with_exception
  has_many :reservations, dependent: :destroy, inverse_of: :property
  has_many_attached :photo

  normalizes :country_code, with: ->(value) { value.strip.upcase.presence }
  normalizes :state, with: ->(value) { value.squish.presence }
  normalizes :city, :street, :street_number, :address_complement, with: ->(value) { value.squish.presence }
  normalizes :virtual_tour_url, with: ->(value) { value.strip.presence }
  normalizes :postal_code, with: ->(value) { value.strip.presence }
  normalizes :cleaning_checklist, with: ->(value) { value.lines.map(&:squish).compact_blank.uniq.join("\n").presence }

  before_validation :normalize_brazilian_address, if: :brazilian_address?
  before_validation :clear_stale_geographic_area
  before_validation :format_structured_address, if: :use_structured_address?

  validates :name, :address, :neighborhood, presence: true
  validates(*STRUCTURED_ADDRESS_FIELDS, presence: true, if: -> { use_structured_address? || structured_address? })
  validates :country_code, format: { with: /\A[A-Z]{2}\z/ }, allow_nil: true
  validates :postal_code, format: { with: /\A[0-9]{8}\z/ }, if: :brazilian_address?
  validates :state, inclusion: { in: GeographicArea::BRAZILIAN_STATES }, if: :brazilian_address?
  validates :bedrooms, :bathrooms, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  # Check-in and checkout defaults are minutes since local midnight.
  validates :check_in_minute, :check_out_minute, numericality: { only_integer: true, in: 0...1440 }
  validates :cleaning_duration_minutes, numericality: { only_integer: true, greater_than: 0 }
  validates :cleaning_buffer_minutes, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  validate :owner_is_host
  validate :checklist_fits
  validate :geographic_area_matches_address
  validate :validate_photos, if: -> { attachment_changes.key?("photo") }
  validate :require_registration_photo, on: :host_registration
  validate :validate_virtual_tour_url
  before_save :upload_photos
  before_save :associate_structured_area, if: :use_structured_address?

  def structured_address?
    STRUCTURED_ADDRESS_FIELDS.any? { |field| self[field].present? } || address_complement.present?
  end

  def display_address
    structured_address? ? address : [address, neighborhood].join(", ")
  end

  def short_street_address
    return [street, street_number].compact_blank.join(", ") if street.present?

    parts = address.to_s.split(",").map(&:strip).compact_blank
    return if parts.empty? || parts.first.match?(SENSITIVE_ADDRESS_PATTERN)
    return parts.first(2).join(", ") if parts[1]&.match?(STREET_NUMBER_PATTERN)

    parts.first if safe_legacy_street?(parts.first)
  end

  def primary_photo
    photo.attachments.min_by(&:id)
  end

  def append_photos(uploads)
    self.photo = photo.blobs.to_a + uploads if uploads.present?
  end

  def remove_photo(photo_id)
    with_lock do
      attachment = photo_attachments.find(photo_id)
      if photo_attachments.count > 1
        attachment.purge_later
        true
      else
        errors.add(:photo, "must keep at least one photo. Add a replacement before removing it.")
        false
      end
    end
  end

  # O que o cleaner faz em cada limpeza deste imóvel: a lista do host ou, sem ela, a padrão.
  def checklist
    cleaning_checklist.to_s.lines.map(&:strip).compact_blank.presence || Booking::DEFAULT_TASKS
  end

  private

  def safe_legacy_street?(value)
    return false if value.blank? || value.match?(SENSITIVE_ADDRESS_PATTERN)

    value.match?(LEADING_NUMBER_STREET) || value.match?(TRAILING_NUMBER_STREET)
  end

  def checklist_fits
    items = cleaning_checklist.to_s.lines
    errors.add(:cleaning_checklist, "can have up to #{MAX_CHECKLIST_ITEMS} items") if items.size > MAX_CHECKLIST_ITEMS
    return unless items.any? { |item| item.strip.length > CHECKLIST_ITEM_LENGTH }

    errors.add(:cleaning_checklist, "items can have up to #{CHECKLIST_ITEM_LENGTH} characters")
  end

  def require_registration_photo
    errors.add(:photo, "must include at least one photo") unless photo.attached?
  end

  def validate_virtual_tour_url
    if will_save_change_to_virtual_tour_url? && !self.class.columns_hash.key?("virtual_tour_url")
      errors.add(:virtual_tour_url, "could not be saved because the server schema is out of date")
      return
    end

    return if virtual_tour_url.blank?
    return if virtual_tour_url.length <= 2048 && KuulaTour.share_uri(virtual_tour_url)

    errors.add(:virtual_tour_url, "must be a valid HTTPS Kuula share link")
  end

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

  def validate_photos
    errors.add(:photo, "collection must contain at most #{MAX_PHOTOS} photos") if photo.blobs.size > MAX_PHOTOS
    errors.add(:photo, "must keep at least one photo") if persisted? && !photo.attached? && photo_attachments.exists?

    Array(attachment_changes.fetch("photo").try(:pending_uploads)).each do |upload|
      content_type = if upload.attachable.is_a?(ActionDispatch::Http::UploadedFile)
                       Marcel::MimeType.for(upload.attachable.tempfile)
                     else
                       upload.blob.content_type
                     end
      errors.add(:photo, "must be a JPEG, PNG or WebP image") unless content_type.in?(PHOTO_CONTENT_TYPES)
      errors.add(:photo, "must be 5 MB or smaller") if upload.blob.byte_size > 5.megabytes
    end
  end

  def upload_photos
    change = attachment_changes["photo"]
    return unless change.respond_to?(:pending_uploads)

    # Upload before saving so a storage rejection cannot change the current collection.
    change.upload
    change.pending_uploads.clear
  rescue ActiveStorage::IntegrityError
    errors.add(:photo, "could not be uploaded. Please try again.")
    throw :abort
  end
end
