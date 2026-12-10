require "net/http"

class MapboxGeocoder
  ENDPOINT = "https://api.mapbox.com/search/geocode/v6/forward".freeze
  AREA_TYPES = %w[neighborhood locality place district].freeze
  class ProviderFailure < StandardError; end
  HTTP_OPTIONS = { use_ssl: true, open_timeout: 2, read_timeout: 2, max_retries: 0 }.freeze

  def self.public_token
    token = ENV["MAPBOX_PUBLIC_TOKEN"].presence || ENV.fetch("MAPBOX_ACCESS_TOKEN", nil)
    token if token&.start_with?("pk.")
  end

  def self.locate(property, exact:)
    new.locate(property, exact: exact)
  end

  def self.map_for(property, exact:)
    (locate(property, exact: true) if exact) || locate(property, exact: false)
  end

  def self.complete_address?(property)
    Property::STRUCTURED_ADDRESS_FIELDS.all? { |field| property.public_send(field).present? } &&
      property.neighborhood.present?
  end

  def initialize(token: ENV["MAPBOX_GEOCODING_TOKEN"].presence || ENV["MAPBOX_ACCESS_TOKEN"].presence)
    @token = token
  end

  def locate(property, exact:)
    return unless lookup_allowed?(property, exact: exact)
    return lookup(property, :exact) if exact

    lookup(property, :neighborhood) || (lookup(property, :city) if city_context?(property))
  rescue ProviderFailure
    nil
  end

  private

  def lookup(property, precision)
    features = request_features(lookup_uri(property, precision))
    return diagnose(precision, :no_results) if features.empty?

    matched_location(features, property, precision)
  rescue ProviderFailure => e
    diagnose(precision, e.message)
    raise
  rescue TypeError
    diagnose(precision, :invalid_response)
  end

  def matched_location(features, property, precision)
    matcher = MapboxFeatureMatch.new(property)
    matches = features.select { |feature| matcher.matches?(feature, precision: precision) }
    return diagnose(precision, :rejected) if matches.empty?
    return diagnose(precision, :ambiguous) unless matches.one?

    location(matches.first, precision)
  end

  def location(feature, precision)
    coordinates = feature.dig("geometry", "coordinates")
    return diagnose(precision, :invalid_coordinates) unless valid_coordinates?(coordinates)

    { coordinates: coordinates, precision: precision == :exact ? "exact" : "approximate_#{precision}" }
  end

  def diagnose(precision, outcome)
    Rails.logger.info("Mapbox geocoding precision=#{precision} outcome=#{outcome}")
    nil
  end

  def lookup_allowed?(property, exact:)
    @token.present? && property.neighborhood.present? && (!exact || self.class.complete_address?(property))
  end

  def city_context?(property)
    [property.city, property.state, property.country_code].all?(&:present?)
  end

  def lookup_uri(property, precision)
    options = { country: property.country_code.presence&.downcase, autocomplete: false,
                permanent: false, limit: 5, access_token: @token }
    URI("#{ENDPOINT}?#{URI.encode_www_form(options.merge(query_fields(property, precision)).compact)}")
  end

  def query_fields(property, precision)
    case precision
    when :exact then exact_query(property)
    when :city then { types: "place", place: property.city, region: property.state }
    when :neighborhood then approximate_query(property)
    end
  end

  def exact_query(property)
    { types: "address", address_number: property.street_number, street: property.street,
      neighborhood: property.neighborhood, place: property.city, region: property.state,
      postcode: property.postal_code }
  end

  def approximate_query(property)
    { types: AREA_TYPES.join(","), q: [property.neighborhood, property.city, property.state].compact_blank.join(", ") }
  end

  def request_features(uri)
    response = Net::HTTP.start(uri.host, uri.port, **HTTP_OPTIONS) { |http| http.get(uri.request_uri) }
    raise ProviderFailure, "http_#{response.code.to_i}" unless response.is_a?(Net::HTTPSuccess)

    decode_features(response.body)
  rescue Net::OpenTimeout, Net::ReadTimeout
    raise ProviderFailure, "timeout"
  rescue JSON::ParserError, Net::HTTPBadResponse
    raise ProviderFailure, "invalid_response"
  rescue OpenSSL::SSL::SSLError, IOError, SocketError, SystemCallError
    raise ProviderFailure, "transport_error"
  end

  def decode_features(body)
    result = JSON.parse(body.to_s)
    raise ProviderFailure, "invalid_response" unless result.is_a?(Hash) && result["features"].is_a?(Array)

    result["features"]
  end

  def valid_coordinates?(coordinates)
    coordinates.is_a?(Array) && coordinates.length == 2 && coordinates.all?(Numeric) &&
      coordinates[0].between?(-180, 180) && coordinates[1].between?(-90, 90)
  end
end
