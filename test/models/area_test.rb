require "test_helper"
require_relative "../support/booking_test_helpers"
require_relative "../support/area_test_helpers"

class AreaTest < ActiveSupport::TestCase
  include BookingTestHelpers
  include AreaTestHelpers

  setup do
    @host = create_user(:host, "area-host@example.test")
    @cleaner = create_user(:cleaner, "area-cleaner@example.test")
  end

  test "distance is the straight line between two points in km" do
    assert_in_delta 4.1, Area.distance_km(COPACABANA, LEBLON), 0.1
    assert_in_delta 0, Area.distance_km(LEBLON, LEBLON), 0.001
    assert_nil Area.distance_km(LEBLON, nil)
    assert_nil Area.distance_km(nil, LEBLON)
  end

  test "property and cleaner writes never geocode or persist temporary coordinates" do
    with_map_lookup(->(*) { flunk "saving must not call Mapbox" }) do
      property = create_property(@host, neighborhood: "Leblon")
      property.update!(neighborhood: "Centro")
      @cleaner.update!(neighborhoods: "Copacabana, Ipanema")
      [property, @cleaner].each do |record|
        record.reload
        assert_nil record.area_latitude
        assert_nil record.area_longitude
        assert_nil record.area_coordinate_source
      end
    end
  end

  test "points of unknown provenance remain in storage but are ignored" do
    property = create_property(@host)
    property.update_columns(area_latitude: LEBLON[0], area_longitude: LEBLON[1])
    property.update!(notes: "New linens.")

    assert_equal LEBLON, [property.reload.area_latitude, property.area_longitude]
    assert_nil property.area_point
    assert_nil property.distance_km_to(place(@cleaner, COPACABANA))
  end

  test "changes to geographic context clear previous coordinates and provenance" do
    property = place(create_property(@host, neighborhood: "Leblon"), LEBLON)
    property.update!(neighborhood: "Centro")
    assert_nil property.reload.area_latitude
    assert_nil property.area_coordinate_source

    @cleaner.update!(neighborhoods: "Leblon, Ipanema")
    place(@cleaner, LEBLON)
    @cleaner.update!(neighborhoods: "Leblon, Centro")
    assert_equal LEBLON, @cleaner.reload.area_point
    @cleaner.update!(neighborhoods: "Centro")
    assert_nil @cleaner.reload.area_point
  end

  test "trusted points preserve existing distance behavior" do
    property = place(create_property(@host), LEBLON)
    assert_nil property.distance_km_to(@cleaner)
    assert_equal 4, property.distance_km_to(place(@cleaner, COPACABANA))
    assert_equal 0, property.distance_km_to(place(@cleaner, LEBLON))
    assert_nil property.distance_km_to(nil)
  end
end
