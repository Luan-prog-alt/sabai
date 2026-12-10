require "test_helper"

class MapboxGeocoderTest < ActiveSupport::TestCase
  class Geocoder < MapboxGeocoder
    attr_accessor :features, :city_features
    attr_reader :query

    private

    def request_features(uri)
      @query = URI.decode_www_form(uri.query).to_h
      query.fetch("types") == "place" && city_features ? city_features : features
    end
  end

  setup do
    @geocoder = Geocoder.new(token: "stub-token")
    @property = Property.new(
      name: "Private Name", address: "42 Private Street, Unit 7", street: "Private Street", street_number: "42",
      address_complement: "Unit 7", neighborhood: "Centro", city: "Saquarema", state: "RJ", country_code: "BR",
      postal_code: "28990000", access_instructions: "Private key code"
    )
  end

  test "structured exact lookup sends the street and number without private fields" do
    @geocoder.features = [address_feature]
    assert_equal({ coordinates: [-43.18, -22.95], precision: "exact" }, @geocoder.locate(@property, exact: true))

    assert_equal({ "address_number" => "42", "street" => "Private Street", "neighborhood" => "Centro",
                   "place" => "Saquarema", "region" => "RJ", "country" => "br", "postcode" => "28990000" },
                 @geocoder.query.slice(*%w[address_number street neighborhood place region country postcode]))
    assert_nil @geocoder.query["q"]
    assert_equal "false", @geocoder.query["permanent"]
    assert_empty @geocoder.query.values & ["Private Name", "Unit 7", "Private key code", @property.address]
  end

  test "approximate lookup disambiguates exact neighborhood names by city state and country" do
    @geocoder.features = [area(city: "Maricá"), area(state: "SP"), area(country: "AR"), area]
    assert_equal "approximate_neighborhood", @geocoder.locate(@property, exact: false).fetch(:precision)
    assert_equal "Centro, Saquarema, RJ", @geocoder.query.fetch("q")
    assert_equal "br", @geocoder.query.fetch("country")
    assert_empty @geocoder.query.keys & %w[street address_number postcode address_line1]
    assert_equal "false", @geocoder.query.fetch("permanent")
  end

  test "compound neighborhood matches a separately confirmed locality without altering the query" do
    @property.neighborhood = "Vila das Flores (São Bento)"
    @geocoder.features = [area(name: "Vila das Flores", locality: "Sao Bento")]

    assert_equal "approximate_neighborhood", @geocoder.locate(@property, exact: false).fetch(:precision)
    assert_equal "Vila das Flores (São Bento), Saquarema, RJ", @geocoder.query.fetch("q")
    assert_equal "Vila das Flores (São Bento)", @property.neighborhood
  end

  test "unconfirmed or divergent locality does not turn a partial neighborhood match into a match" do
    @property.neighborhood = "Vila das Flores (São Bento)"
    [nil, "São Miguel"].each do |locality|
      @geocoder.features = [area(name: "Vila das Flores", locality: locality)]
      assert_nil @geocoder.locate(@property, exact: false)
    end
  end

  test "city fallback requires a unique matching place and has its own precision" do
    @geocoder.features = [area(city: "Maricá"), area(name: "Outro Bairro")]
    @geocoder.city_features = [city_feature(name: "Maricá"), city_feature(state: "SP"), city_feature(country: "AR"), city_feature]

    assert_equal "approximate_city", @geocoder.locate(@property, exact: false).fetch(:precision)
    assert_equal({ "types" => "place", "place" => "Saquarema", "region" => "RJ", "country" => "br" },
                 @geocoder.query.slice("types", "place", "region", "country"))
    assert_empty @geocoder.query.keys & %w[q street address_number postcode]

    @geocoder.city_features = [city_feature, city_feature]
    assert_nil @geocoder.locate(@property, exact: false)
  end

  test "a validated neighborhood wins even when a city fallback is available" do
    @geocoder.features = [area]
    @geocoder.city_features = [city_feature]
    assert_equal "approximate_neighborhood", @geocoder.locate(@property, exact: false).fetch(:precision)
    assert @geocoder.query.key?("q")
  end

  test "rooftop from the wrong city and a street from the right city are both rejected as exact" do
    wrong_city_address = address_feature(city: "Maricá")
    street = feature("feature_type" => "street", "name" => "Private Street",
                     "context" => context("Saquarema", "RJ", "BR"))
    @geocoder.features = [wrong_city_address, street]

    assert_nil @geocoder.locate(@property, exact: true)
  end

  test "ambiguous or inaccurate features and mismatched addresses are rejected" do
    [
      [address_feature(accuracy: "interpolated")],
      [address_feature(confidence: "medium")],
      [address_feature(number: "43")],
      [address_feature(city: "Maricá")],
      [address_feature, address_feature],
      []
    ].each do |features|
      @geocoder.features = features
      assert_nil @geocoder.locate(@property, exact: true)
    end
    @geocoder.features = [area, area]
    assert_nil @geocoder.locate(@property, exact: false)
  end

  test "legacy addresses only geocode the neighborhood without inferring context" do
    property = Property.new(address: "42 Private Street, Unit 7", neighborhood: "Centro")
    assert_nil @geocoder.locate(property, exact: true)
    assert_nil @geocoder.query

    @geocoder.features = [area]
    assert_equal "approximate_neighborhood", @geocoder.locate(property, exact: false).fetch(:precision)
    assert_equal "Centro", @geocoder.query.fetch("q")
    assert_nil @geocoder.query["country"]
  end

  test "timeout connection failures and HTTP errors leave the map unavailable" do
    geocoder = MapboxGeocoder.new(token: "stub-token")
    http_error = Object.new
    http_error.define_singleton_method(:get) { |_| Net::HTTPServiceUnavailable.new("1.1", "503", "Unavailable") }

    [Net::ReadTimeout.new, SocketError.new, http_error].each do |failure|
      with_http_failure(failure) { assert_nil geocoder.locate(@property, exact: false) }
    end
  end

  test "diagnostics distinguish outcomes without recording tokens address or coordinates" do
    output = StringIO.new
    original = Rails.logger
    Rails.logger = Logger.new(output)
    geocoder = MapboxGeocoder.new(token: "private-test-token")
    http_error = Object.new
    http_error.define_singleton_method(:get) { |_| Net::HTTPServiceUnavailable.new("1.1", "503", "Unavailable") }
    with_http_failure(http_error) { geocoder.locate(@property, exact: true) }
    with_http_failure(Net::ReadTimeout.new) { geocoder.locate(@property, exact: true) }
    @geocoder.features = []
    @geocoder.locate(@property, exact: true)
    @geocoder.features = [address_feature(city: "Maricá")]
    @geocoder.locate(@property, exact: true)
    @geocoder.features = [address_feature, address_feature]
    @geocoder.locate(@property, exact: true)

    %w[http_503 timeout no_results rejected ambiguous].each { |reason| assert_includes output.string, "outcome=#{reason}" }
    ["private-test-token", "stub-token", "Private Street", "28990000", "-43.18"].each do |private_value|
      assert_not_includes output.string, private_value
    end
  ensure
    Rails.logger = original
  end

  private

  def with_http_failure(failure)
    original = Net::HTTP.method(:start)
    Net::HTTP.define_singleton_method(:start) do |*, **, &block|
      raise failure if failure.is_a?(Exception)

      block.call(failure)
    end
    yield
  ensure
    Net::HTTP.define_singleton_method(:start, original)
  end

  def area(city: "Saquarema", state: "RJ", country: "BR", name: "Centro", locality: nil)
    details = context(city, state, country)
    details["locality"] = { "name" => locality } if locality
    feature("feature_type" => "neighborhood", "name" => name, "context" => details)
  end

  def city_feature(name: "Saquarema", state: "RJ", country: "BR")
    feature("feature_type" => "place", "name" => name, "context" => context(name, state, country))
  end

  def address_feature(accuracy: "rooftop", confidence: "exact", number: "42", city: "Saquarema")
    details = context(city, "RJ", "BR").merge(
      "address" => { "address_number" => number, "street_name" => "Private Street" },
      "postcode" => { "name" => "28990-000" }, "neighborhood" => { "name" => "Centro" }
    )
    feature("feature_type" => "address", "coordinates" => { "accuracy" => accuracy },
            "match_code" => { "confidence" => confidence }, "context" => details)
  end

  def feature(properties)
    { "geometry" => { "coordinates" => [-43.18, -22.95] }, "properties" => properties }
  end

  def context(city, state, country)
    { "place" => { "name" => city }, "region" => { "region_code_full" => "#{country}-#{state}" },
      "country" => { "country_code" => country } }
  end
end
