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

  test "distance is the straight line between two points, in km" do
    assert_in_delta 4.1, Area.distance_km(COPACABANA, LEBLON), 0.1
    assert_in_delta 0, Area.distance_km(LEBLON, LEBLON), 0.001
    assert_nil Area.distance_km(LEBLON, nil)
    assert_nil Area.distance_km(nil, LEBLON)
  end

  test "tests never reach the maps API" do
    with_geocoder(->(*) { flunk "the geocoder must not be called in tests" }) do
      assert_nil Area.locate("Leblon")
    end
  end

  test "locating sends only the neighborhood name and returns latitude then longitude" do
    asked = []
    geocoder = lambda do |place, exact:|
      asked << [place.to_h, exact]
      { coordinates: LEBLON.reverse, precision: "approximate" }
    end

    with_locating_enabled { with_geocoder(geocoder) { assert_equal LEBLON, Area.locate("Leblon") } }

    assert_equal [[{ neighborhood: "Leblon" }, false]], asked
  end

  test "locating falls back to nothing when the map has no answer or the name is blank" do
    with_locating_enabled do
      with_geocoder(->(*, **) {}) { assert_nil Area.locate("Nowhere") }
      with_geocoder(->(*, **) { flunk "blank names are not looked up" }) { assert_nil Area.locate(" ") }
    end
  end

  test "a property stores the point of its neighborhood, never of its address" do
    with_area_locator(LEBLON) do |names|
      property = create_property(@host, neighborhood: "Leblon", address: "742 Private Lane")

      assert_equal LEBLON, property.area_point
      assert_equal ["Leblon"], names

      property.update!(notes: "New linens.")
      assert_equal ["Leblon"], names, "saving without changing the neighborhood does not look it up again"
    end
  end

  test "an unknown neighborhood clears the point instead of keeping the old one" do
    property = place(create_property(@host), LEBLON)

    with_area_locator(nil) { property.update!(neighborhood: "Nowhere") }

    assert_nil property.area_point
  end

  test "coordinates written by hand skip the map lookup" do
    with_area_locator(COPACABANA) do |names|
      property = Property.create!(user: @host, name: "Seeded", address: "1 Seed Street", neighborhood: "Leblon",
                                  bedrooms: 1, bathrooms: 1, area_latitude: LEBLON[0], area_longitude: LEBLON[1])

      assert_equal LEBLON, property.area_point
      assert_empty names
    end
  end

  test "a cleaner is placed in the first neighborhood they serve" do
    with_area_locator(COPACABANA) do |names|
      @cleaner.update!(neighborhoods: " Copacabana , Ipanema")

      assert_equal COPACABANA, @cleaner.area_point
      assert_equal ["Copacabana"], names
    end
  end

  test "distance between a property and a cleaner is a whole number of km, or nothing" do
    property = place(create_property(@host), LEBLON)

    assert_nil property.distance_km_to(@cleaner)
    assert_equal 4, property.distance_km_to(place(@cleaner, COPACABANA))
    assert_equal 0, property.distance_km_to(place(@cleaner, LEBLON))
    assert_nil property.distance_km_to(nil)
  end

  private

  def with_locating_enabled
    Rails.configuration.x.locate_areas = true
    yield
  ensure
    Rails.configuration.x.locate_areas = false
  end

  def with_geocoder(replacement)
    original = MapboxGeocoder.method(:locate)
    MapboxGeocoder.define_singleton_method(:locate, &replacement)
    yield
  ensure
    MapboxGeocoder.define_singleton_method(:locate, original)
  end
end
