class MapboxFeatureMatch
  COMPOUND_NEIGHBORHOOD = /\A([^()]+?)\s+\(([^()]+)\)\z/

  def initialize(property)
    @property = property
  end

  def matches?(feature, precision:)
    details = feature["properties"] if feature.is_a?(Hash)
    return false unless details.is_a?(Hash)
    return false unless details["context"].nil? || details["context"].is_a?(Hash)
    return false unless matches_context?(details)

    case precision
    when :exact then exact?(details)
    when :city then details["feature_type"] == "place" && same?(details["name"], @property.city)
    when :neighborhood then neighborhood?(details)
    end
  end

  private

  def matches_context?(details)
    geographic_components(details).all? do |field, values|
      expected = @property.public_send(field)
      expected.blank? || values.any? { |value| same?(value, expected) }
    end
  end

  def geographic_components(details)
    context = details["context"] || {}
    country = context.dig("country", "country_code")
    city = details["feature_type"] == "place" ? details["name"] : context.dig("place", "name")
    region = context["region"]
    region = {} unless region.is_a?(Hash)
    full_code = region["region_code_full"].to_s.upcase

    { country_code: [country], city: [city],
      state: [region["name"], region["region_code"], full_code, full_code.delete_prefix("#{country.to_s.upcase}-")] }
  end

  def neighborhood?(details)
    return false unless details["feature_type"] == "neighborhood"

    locality = details.dig("context", "locality", "name")
    details.values_at("name", "name_preferred").any? { |name| matches_neighborhood?(name, locality) }
  end

  def matches_neighborhood?(name, locality)
    compound = COMPOUND_NEIGHBORHOOD.match(@property.neighborhood.to_s.strip)
    return same?(name, @property.neighborhood) unless compound

    same?(name, compound[1]) && same?(locality, compound[2])
  end

  def exact?(details)
    details["feature_type"] == "address" && details.dig("coordinates", "accuracy") == "rooftop" &&
      details.dig("match_code", "confidence") == "exact" && matches_exact_address?(details["context"] || {})
  end

  def matches_exact_address?(context)
    street = context.dig("address", "street_name") || context.dig("street", "name")
    neighborhood = context.dig("neighborhood", "name")
    same?(context.dig("address", "address_number"), @property.street_number) &&
      same?(street, @property.street) &&
      normalize_postcode(context.dig("postcode", "name")) == normalize_postcode(@property.postal_code) &&
      (neighborhood.blank? || matches_neighborhood?(neighborhood, context.dig("locality", "name")))
  end

  def same?(first, second)
    first.present? && GeographicArea.normalize_component(first) == GeographicArea.normalize_component(second)
  end

  def normalize_postcode(value)
    value.to_s.upcase.delete(" -")
  end
end
