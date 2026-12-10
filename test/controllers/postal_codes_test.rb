require "test_helper"
require_relative "../support/booking_test_helpers"

class PostalCodesTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  test "anonymous users and non hosts cannot call the provider" do
    with_lookup(->(*) { flunk "unauthorized requests must not reach ViaCEP" }) do
      get host_postal_code_path(format: :json), params: { cep: "28990000" }
      assert_response :unauthorized

      %i[cleaner admin].each do |role|
        sign_in create_user(role, "postal-#{role}@example.test")
        get host_postal_code_path(format: :json), params: { cep: "28990000" }
        assert_response :forbidden
        sign_out :user
      end
    end
  end

  test "host receives suggested fields and actionable HTTP statuses" do
    sign_in create_user(:host, "postal-host@example.test")
    statuses = { found: 200, partial: 200, invalid: 422, not_found: 404,
                 timeout: 504, invalid_response: 502, unavailable: 503 }
    statuses.each do |status, code|
      match = status == :found ? { city: "Saquarema" } : {}
      lookup = ->(_cep) { ViaCep::Result.new(status, match) }
      with_lookup(lookup) do
        get host_postal_code_path(format: :json), params: { cep: "28990-000" }
        assert_response code
        assert_equal({ "status" => status.to_s, "address" => match.stringify_keys }, response.parsed_body)
        assert_includes response.headers["Cache-Control"], "no-store"
      end
    end
  end

  test "non Brazilian address form leaves the postal code unrestricted" do
    host = create_user(:host, "international-postal-host@example.test")
    property = create_property(host, country_code: "CA", postal_code: "A1A 1A1", state: "NL",
                                     city: "St. John's", street: "Water Street", street_number: "10")
    sign_in host

    get edit_host_property_path(property)

    assert_select "input[name='property[postal_code]'][type=text][value='A1A 1A1']"
    assert_select "input[name='property[postal_code]'][maxlength]", count: 0
    assert_select "input[name='property[postal_code]'][inputmode=numeric]", count: 0
  end

  private

  def with_lookup(lookup)
    original = ViaCep.method(:lookup)
    ViaCep.define_singleton_method(:lookup, &lookup)
    yield
  ensure
    ViaCep.define_singleton_method(:lookup, original)
  end
end
