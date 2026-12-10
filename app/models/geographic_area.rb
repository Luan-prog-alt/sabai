class GeographicArea < ApplicationRecord
  BRAZILIAN_STATES = %w[AC AL AP AM BA CE DF ES GO MA MT MS MG PA PB PR PE PI RJ RN RS RO RR SC SP SE TO].freeze
  IDENTITY_FIELDS = %w[country_code normalized_state normalized_city normalized_neighborhood].freeze

  has_many :properties, dependent: :restrict_with_error, inverse_of: :geographic_area
  has_many :cleaner_service_areas, dependent: :restrict_with_error, inverse_of: :geographic_area

  normalizes :country_code, with: ->(value) { value.strip.upcase }
  normalizes :state, :city, :neighborhood, with: lambda(&:squish)

  before_validation :normalize_identity

  validates :country_code, format: { with: /\A[A-Z]{2}\z/ }
  validates :state, inclusion: { in: BRAZILIAN_STATES }, if: -> { country_code == "BR" }
  validates :normalized_state, :normalized_city, :normalized_neighborhood, presence: true
  validates :normalized_neighborhood, uniqueness: { scope: %i[country_code normalized_state normalized_city] }

  validate :identity_does_not_change, on: :update

  def self.normalize_component(value)
    value.to_s.unicode_normalize(:nfd).gsub(/(\p{Latin})\p{M}+/, '\1').unicode_normalize.downcase.squish
  end

  def self.resolve!(country_code:, state:, city:, neighborhood:)
    identity = { country_code: country_code, normalized_state: normalize_component(state),
                 normalized_city: normalize_component(city),
                 normalized_neighborhood: normalize_component(neighborhood) }
    find_by(identity) || create_or_find_by!(identity) do |area|
      area.assign_attributes(state: state, city: city, neighborhood: neighborhood)
    end
  rescue ActiveRecord::RecordInvalid => e
    raise unless e.record.errors.of_kind?(:normalized_neighborhood, :taken)

    find_by!(identity)
  end

  def matches_location?(country_code:, state:, city:, neighborhood:)
    self.country_code == country_code &&
      self.class.normalize_component(self.state) == self.class.normalize_component(state) &&
      self.class.normalize_component(self.city) == self.class.normalize_component(city) &&
      self.class.normalize_component(self.neighborhood) == self.class.normalize_component(neighborhood)
  end

  private

  def identity_does_not_change
    return unless changes_to_save.keys.intersect?(IDENTITY_FIELDS)

    errors.add(:base, "The geographic area's identity cannot change")
  end

  def normalize_identity
    self.state = state&.upcase if country_code == "BR"
    self.normalized_state = self.class.normalize_component(state)
    self.normalized_city = self.class.normalize_component(city)
    self.normalized_neighborhood = self.class.normalize_component(neighborhood)
  end
end
