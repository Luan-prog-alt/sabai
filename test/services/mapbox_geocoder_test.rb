require "test_helper"

class MapboxGeocoderTest < ActiveSupport::TestCase
  class Geocoder < MapboxGeocoder
    attr_accessor :features
    attr_reader :query

    private

    def request_features(uri)
      @query = URI.decode_www_form(uri.query).to_h
      features
    end
  end

  setup do
    @geocoder = Geocoder.new(token: "stub-token", locality: nil, country: nil)
    @property = Property.new(address: "42 Private Street", neighborhood: "Test Neighborhood")
  end

  test "approximate search sends only the area and uses temporary geocoding" do
    @geocoder.features = [area]
    assert_equal({ coordinates: [-43.18, -22.95], precision: "approximate" },
                 @geocoder.locate(@property, exact: false))
    assert_includes @geocoder.query.fetch("q"), @property.neighborhood
    assert_not_includes @geocoder.query.fetch("q"), @property.address
    assert_equal "false", @geocoder.query.fetch("permanent")
    assert_equal "false", @geocoder.query.fetch("autocomplete")
  end

  test "ambiguous or inaccurate coordinates do not produce a map result" do
    @geocoder.features = [area, area]
    assert_nil @geocoder.locate(@property, exact: false)

    @geocoder.features = [address_feature("interpolated")]
    assert_nil @geocoder.locate(@property, exact: true)
  end

  test "exact search returns a high-confidence rooftop match" do
    @geocoder.features = [address_feature("rooftop")]
    assert_equal({ coordinates: [-43.18, -22.95], precision: "exact" },
                 @geocoder.locate(@property, exact: true))
    assert_includes @geocoder.query.fetch("q"), @property.address
  end

  test "a trusted city and country disambiguate neighborhoods with the same name" do
    geocoder = Geocoder.new(token: "stub-token", locality: "Rio de Janeiro, Brasil", country: "BR")
    @property.neighborhood = "Leblon"
    rio = area(city: "Rio de Janeiro")
    campo_grande = area(city: "Campo Grande")
    other_country = area(city: "Rio de Janeiro", country: "AR")

    geocoder.features = [campo_grande, other_country]
    assert_nil geocoder.locate(@property, exact: false)
    geocoder.features = [campo_grande, rio]
    assert_equal "approximate", geocoder.locate(@property, exact: false).fetch(:precision)
    assert_equal "Leblon, Rio de Janeiro, Brasil", geocoder.query.fetch("q")
    assert_equal "br", geocoder.query.fetch("country")
  end

  private

  def area(city: "Test City", country: "BR")
    { "geometry" => { "coordinates" => [-43.18, -22.95] },
      "properties" => { "feature_type" => "neighborhood", "name" => @property.neighborhood,
                        "context" => { "place" => { "name" => city }, "country" => { "country_code" => country } } } }
  end

  def address_feature(accuracy)
    { "geometry" => { "coordinates" => [-43.18, -22.95] },
      "properties" => { "feature_type" => "address", "coordinates" => { "accuracy" => accuracy },
                        "match_code" => { "confidence" => "exact" } } }
  end
end
