require "net/http"

class MapboxGeocoder
  ENDPOINT = "https://api.mapbox.com/search/geocode/v6/forward".freeze
  AREA_TYPES = %w[neighborhood locality place district].freeze
  HTTP_OPTIONS = { use_ssl: true, open_timeout: 2, read_timeout: 2, max_retries: 0 }.freeze

  def self.public_token
    token = ENV["MAPBOX_PUBLIC_TOKEN"].presence || ENV.fetch("MAPBOX_ACCESS_TOKEN", nil)
    token if token&.start_with?("pk.")
  end

  def self.locate(property, exact:)
    new.locate(property, exact: exact)
  end

  def initialize(token: ENV["MAPBOX_GEOCODING_TOKEN"].presence || ENV["MAPBOX_ACCESS_TOKEN"].presence,
                 locality: ENV["MAPBOX_LOCALITY"].presence, country: ENV["MAPBOX_COUNTRY"].presence)
    @token = token
    @locality = locality&.strip.presence
    @city = @locality.partition(",").first.strip if @locality
    @country = country&.strip&.downcase.presence
  end

  def locate(property, exact:)
    return unless @token

    uri = lookup_uri(property, exact: exact)
    features = request_features(uri).select { |feature| matching_feature?(feature, property, exact: exact) }
    return unless features.one?

    coordinates = features.first.dig("geometry", "coordinates")
    return unless valid_coordinates?(coordinates)

    { coordinates: coordinates, precision: exact ? "exact" : "approximate" }
  end

  private

  def lookup_uri(property, exact:)
    query = [exact ? property.address : property.neighborhood, @locality].compact.join(", ")
    uri = URI(ENDPOINT)
    options = {
      q: query, types: exact ? "address" : AREA_TYPES.join(","),
      country: @country, autocomplete: false, permanent: false, limit: 2, access_token: @token
    }
    uri.query = URI.encode_www_form(options.compact)
    uri
  end

  def request_features(uri)
    response = Net::HTTP.start(uri.host, uri.port, **HTTP_OPTIONS) do |http|
      http.get(uri.request_uri)
    end
    return [] unless response.is_a?(Net::HTTPSuccess)

    result = JSON.parse(response.body)
    result.is_a?(Hash) && result["features"].is_a?(Array) ? result["features"] : []
  rescue Net::OpenTimeout, Net::ReadTimeout, OpenSSL::SSL::SSLError, IOError, SocketError,
         SystemCallError, JSON::ParserError
    []
  end

  def valid_coordinates?(coordinates)
    coordinates.is_a?(Array) && coordinates.length == 2 && coordinates.all?(Numeric) &&
      coordinates[0].between?(-180, 180) && coordinates[1].between?(-90, 90)
  end

  def matching_feature?(feature, property, exact:)
    details = feature.fetch("properties", {})
    return false unless matches_geographic_context?(details)

    if exact
      details["feature_type"] == "address" && details.dig("coordinates", "accuracy") == "rooftop" &&
        details.dig("match_code", "confidence") == "exact"
    else
      AREA_TYPES.include?(details["feature_type"]) &&
        [details["name"], details["name_preferred"]].compact.any? { |name| name.casecmp?(property.neighborhood.strip) }
    end
  end

  def matches_geographic_context?(details)
    return false if @country && !@country.casecmp?(details.dig("context", "country", "country_code").to_s)
    return true unless @city

    place = details.dig("context", "place", "name")
    place ||= details["name"] if details["feature_type"] == "place"
    @city.casecmp?(place.to_s)
  end
end
