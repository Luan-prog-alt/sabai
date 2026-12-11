require "test_helper"
require_relative "../support/booking_test_helpers"

class HostPropertyOperationalSettingsTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "property-settings@example.test")
    @property = create_property(@host)
    sign_in @host
  end

  test "new and edit show the saved operational settings as hours and minutes" do
    get new_host_property_path
    assert_response :success
    assert_select "h2", text: "Cleaning & reservation settings"
    assert_select "input[type=text][name='property[check_in_time]'][value='15:00']"
    assert_select "input[type=text][name='property[check_out_time]'][value='11:00']"
    assert_select "input[name='property[cleaning_duration][hours]'][value='2']"
    assert_select "input[name='property[cleaning_buffer][minutes]'][value='30']"

    post host_properties_path, params: { property: {
      name: "Turnover studio", address: "100 Main Street", neighborhood: "Downtown", bedrooms: 1, bathrooms: 1,
      photo: [photo_upload], check_in_time: "00:00", check_out_time: "13:00",
      cleaning_duration: { hours: 2, minutes: 15 }, cleaning_buffer: { hours: 0, minutes: 0 }
    } }
    assert_redirected_to host_properties_path
    property = @host.properties.find_by!(name: "Turnover studio")
    assert_equal [0, 780, 135, 0], operational_settings(property)
    get edit_host_property_path(property)
    assert_select "input[type=text][name='property[check_in_time]'][value='00:00']"
    assert_select "input[name='property[cleaning_duration][minutes]'][value='15']"
  end

  test "operational settings with a deficit save without changing reservations or bookings" do
    starts = (ScheduleClock.today + 2).in_time_zone + 10.hours
    cleaner = create_user(:cleaner, "operations-cleaner@example.test")
    create_availability(cleaner, starts.wday)
    booking = request_booking(host: @host, cleaner: cleaner, property: @property,
                              starts_at: starts, ends_at: starts + 1.hour)
    reservation = @property.reservations.create!(check_in_at: starts - 1.day, check_out_at: starts)
    booking_before = booking.attributes
    reservation_before = reservation.attributes
    patch host_property_path(@property), params: { property: {
      check_in_time: "15:00", check_out_time: "13:00",
      cleaning_duration: { hours: 2, minutes: 0 }, cleaning_buffer: { hours: 0, minutes: 30 }
    } }
    assert_redirected_to host_properties_path
    assert_equal 780, @property.reload.check_out_minute
    assert_equal reservation_before, reservation.reload.attributes
    assert_equal booking_before, booking.reload.attributes
  end

  test "rejects malformed operational settings without replacing saved values" do
    patch host_property_path(@property), params: { property: {
      check_in_time: "24:00", check_out_time: "11:7",
      cleaning_duration: { hours: 2, minutes: 99 }, cleaning_buffer: { hours: 0, minutes: -1 }
    } }
    assert_response :unprocessable_entity
    assert_select "[role=alert] li", count: 4
    assert_equal [900, 660, 120, 30], operational_settings(@property.reload)
  end

  test "property edit can reuse its existing demo neighborhood point without geocoding" do
    original_public_token = MapboxGeocoder.method(:public_token)
    MapboxGeocoder.define_singleton_method(:public_token) { "pk.test" }
    coordinates = [-43.18, -22.95]
    @property.update!(area_coordinate_source: AreaLocated::DEMO_SOURCE, area_latitude: coordinates.last,
                      area_longitude: coordinates.first)
    sign_in @host

    get edit_host_property_path(@property)

    assert_response :success
    assert_select "[data-property-map-initial-location-value]" do |elements|
      data = JSON.parse(elements.sole["data-property-map-initial-location-value"])
      assert_equal({ "coordinates" => coordinates, "precision" => "approximate_neighborhood" }, data)
    end
  ensure
    MapboxGeocoder.define_singleton_method(:public_token, original_public_token)
  end

  private

  def operational_settings(property)
    property.attributes.values_at(*%w[check_in_minute check_out_minute cleaning_duration_minutes
                                      cleaning_buffer_minutes])
  end

  def photo_upload
    Rack::Test::UploadedFile.new(Rails.root.join("app/assets/images/sabai-cleaning.webp"), "image/webp")
  end
end
