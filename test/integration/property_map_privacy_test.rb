require "test_helper"
require_relative "../support/job_board_test_helpers"

class PropertyMapPrivacyTest < ActionDispatch::IntegrationTest
  include JobBoardTestHelpers

  AREA = [-43.18, -22.95].freeze
  PRECISE = [-43.187654, -22.954321].freeze

  setup do
    setup_job_board
    @booking = request_booking(host: @host, cleaner: @cleaner, property: @property,
                               starts_at: @starts_at, ends_at: @starts_at + 2.hours)
    @calls = []
    @original_locate = MapboxGeocoder.method(:locate)
    calls = @calls
    MapboxGeocoder.define_singleton_method(:locate) do |property, exact:|
      calls << [property.id, exact]
      { coordinates: exact ? PRECISE : AREA, precision: exact ? "exact" : "approximate_neighborhood" }
    end
  end

  teardown do
    MapboxGeocoder.define_singleton_method(:locate, @original_locate)
  end

  test "host map uses the selected owned property and only its approximate area before booking" do
    second_property = create_property(@host, name: "Second property")
    sign_in @host

    get new_host_property_booking_path(@property, format: :json)
    assert_map AREA, "approximate_neighborhood", "marker" => "host", "pins" => []

    get new_host_property_booking_path(second_property, format: :json)
    assert_map AREA, "approximate_neighborhood", "marker" => "host", "pins" => []
    assert_equal [[@property.id, false], [second_property.id, false]], @calls
  end

  test "host keeps exact access while the assigned cleaner needs an authorized state" do
    assert_booking_maps AREA, "approximate_neighborhood"

    @booking.accept!
    assert_booking_maps PRECISE, "exact"

    @booking.cancel!
    assert_booking_maps AREA, "approximate_neighborhood"
    assert_equal [true, false, true, true, true, false], @calls.map(&:last)
  end

  test "other users cannot cause a geocode lookup for the booking or property" do
    @booking.accept!
    other_host = create_user(:host, "other-map-host@example.test")

    sign_in other_host
    get host_booking_path(@booking, format: :json)
    assert_response :not_found

    sign_in other_host
    get new_host_property_booking_path(@property, format: :json)
    assert_response :not_found
    sign_out other_host

    sign_in @rival
    get cleaner_booking_path(@booking, format: :json)
    assert_response :not_found
    sign_out @rival

    get cleaner_booking_path(@booking, format: :json)
    assert_response :unauthorized
    assert_empty @calls
  end

  test "cleaner booking HTML never embeds coordinates, even while the JSON map is unlocked" do
    sign_in @cleaner
    get cleaner_booking_path(@booking)
    assert_response :success
    assert_not_includes response.body, @property.address

    @booking.accept!
    get cleaner_booking_path(@booking)
    assert_response :success
    assert_includes response.body, @property.address
    PRECISE.each { |coordinate| assert_not_includes response.body, coordinate.to_s }

    @booking.cancel!
    get cleaner_booking_path(@booking)
    assert_response :success
    assert_not_includes response.body, @property.address
    PRECISE.each { |coordinate| assert_not_includes response.body, coordinate.to_s }
    assert_empty @calls
  end

  test "host cancellation revokes the assigned cleaner's precise map on booking refresh" do
    original_public_token = MapboxGeocoder.method(:public_token)
    MapboxGeocoder.define_singleton_method(:public_token) { "pk.test-token" }
    @booking.accept!
    sign_in @cleaner
    get cleaner_booking_path(@booking, format: :json)
    assert_map PRECISE, "exact"
    sign_out @cleaner

    sign_in @host
    patch cancel_host_booking_path(@booking)
    assert_redirected_to host_booking_path(@booking)
    assert @booking.reload.cancelled?
    sign_out @host

    sign_in @cleaner
    get cleaner_booking_path(@booking)
    assert_response :success
    assert_select '[data-controller="property-map"][data-action*="turbo:before-render@document->property-map#beforeRender"]'
    assert_select '[data-controller="property-map"][data-action*="turbo:render@document->property-map#afterRender"]'
    assert_not_includes response.body, @property.address
    assert_not_includes response.body, @property.access_instructions

    get cleaner_booking_path(@booking, format: :json)
    assert_map AREA, "approximate_neighborhood"
    assert_equal [[@property.id, true], [@property.id, false]], @calls
  ensure
    MapboxGeocoder.define_singleton_method(:public_token, original_public_token)
  end

  test "owner can preview submitted fields without changing the property" do
    sign_in @host
    original_address = @property.address
    assert_no_difference ["Property.count", "GeographicArea.count"] do
      post location_preview_host_properties_path(format: :json), params: { property: preview_address }, as: :json
      assert_map PRECISE, "exact"
      post location_preview_host_property_path(@property, format: :json),
           params: { property: preview_address }, as: :json
      assert_map PRECISE, "exact"
    end

    assert_equal original_address, @property.reload.address
    assert_nil @property.area_latitude
    assert_nil @property.area_longitude
    assert_equal [[nil, true], [nil, true]], @calls
  end

  test "unauthorized and incomplete previews cannot reach Mapbox" do
    path = location_preview_host_property_path(@property, format: :json)
    post path, params: { property: preview_address }, as: :json
    assert_response :unauthorized

    sign_in @cleaner
    post path, params: { property: preview_address }, as: :json
    assert_redirected_to root_path
    sign_in create_user(:host, "other-preview@example.test")
    post path, params: { property: preview_address }, as: :json
    assert_response :not_found

    sign_in @host
    post path, params: { property: preview_address.except(:street_number) }, as: :json
    assert_response :unprocessable_entity
    assert_empty @calls
  end

  test "a failed precise lookup falls back to an explicitly approximate map" do
    calls = @calls
    MapboxGeocoder.define_singleton_method(:locate) do |_property, exact:|
      calls << exact
      { coordinates: AREA, precision: "approximate_neighborhood" } unless exact
    end

    sign_in @host
    get host_booking_path(@booking, format: :json)
    assert_map AREA, "approximate_neighborhood"
    assert_equal [true, false], @calls
  end

  test "Rails filters private property fields from logged request parameters" do
    fields = preview_address.stringify_keys.merge("address_complement" => "Private unit",
                                                 "access_instructions" => "Private code")
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    filtered = filter.filter("property" => fields).fetch("property")

    %w[street street_number postal_code address_complement access_instructions].each do |field|
      assert_equal "[FILTERED]", filtered.fetch(field)
    end
  end

  private

  def preview_address
    { country_code: "BR", postal_code: "28990000", state: "RJ", city: "Saquarema", neighborhood: "Centro",
      street: "Rua de Teste", street_number: "42" }
  end

  def assert_booking_maps(coordinates, precision)
    { @host => host_booking_path(@booking, format: :json),
      @cleaner => cleaner_booking_path(@booking, format: :json) }.each do |user, path|
      sign_in user
      get path
      user.host? ? assert_map(PRECISE, "exact") : assert_map(coordinates, precision)
      sign_out user
    end
  end

  def assert_map(coordinates, precision, extra = {})
    assert_response :success
    assert_equal({ "coordinates" => coordinates, "precision" => precision }.merge(extra), response.parsed_body)
    assert_includes response.headers.fetch("Cache-Control"), "no-store"
  end
end
