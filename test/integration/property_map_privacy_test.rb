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
      { coordinates: exact ? PRECISE : AREA, precision: exact ? "exact" : "approximate" }
    end
  end

  teardown do
    MapboxGeocoder.define_singleton_method(:locate, @original_locate)
  end

  test "host map uses the selected owned property and only its approximate area before booking" do
    second_property = create_property(@host, name: "Second property")
    sign_in @host

    get new_host_property_booking_path(@property, format: :json)
    assert_map AREA, "approximate"

    get new_host_property_booking_path(second_property, format: :json)
    assert_map AREA, "approximate"
    assert_equal [[@property.id, false], [second_property.id, false]], @calls
  end

  test "exact coordinates are visible to both booking participants only during authorized states" do
    assert_booking_maps AREA, "approximate"

    @booking.accept!
    assert_booking_maps PRECISE, "exact"

    @booking.cancel!
    assert_booking_maps AREA, "approximate"
    assert_equal [false, false, true, true, false, false], @calls.map(&:last)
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

  private

  def assert_booking_maps(coordinates, precision)
    { @host => host_booking_path(@booking, format: :json),
      @cleaner => cleaner_booking_path(@booking, format: :json) }.each do |user, path|
      sign_in user
      get path
      assert_map coordinates, precision
      sign_out user
    end
  end

  def assert_map(coordinates, precision)
    assert_response :success
    assert_equal({ "coordinates" => coordinates, "precision" => precision }, response.parsed_body)
    assert_includes response.headers.fetch("Cache-Control"), "no-store"
  end
end
