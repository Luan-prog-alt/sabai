require "test_helper"
require_relative "../support/job_board_test_helpers"
require_relative "../support/area_test_helpers"

class MapPinsTest < ActiveSupport::TestCase
  include JobBoardTestHelpers
  include AreaTestHelpers

  PRECISE = [-22.9723456, -43.1854321].freeze

  setup { setup_job_board }

  test "a point is the rounded neighborhood point, longitude first" do
    place(@cleaner, PRECISE)

    assert_equal [-43.185, -22.972], MapPins.point(@cleaner)
    assert_nil MapPins.point(@rival)
    assert_nil MapPins.point(nil)
  end

  test "a point without the demo source is never used" do
    @cleaner.update_columns(area_latitude: -22.97, area_longitude: -43.18, area_coordinate_source: nil)

    assert_nil MapPins.point(@cleaner)
  end

  test "the host map centers on the geocoded location and lists nearby cleaners, closest first" do
    place(@cleaner, [-22.975, -43.19])
    place(@rival, COPACABANA)
    location = { coordinates: [-43.185, -22.972], precision: "approximate_neighborhood" }

    map = MapPins.around_property(@property, location: location, cleaners: User.cleaners)

    assert_equal location.merge(marker: "host"), map.except(:pins)
    assert_equal [["cleaner", "Rita Rival"], ["cleaner", "Caio Cleaner"]], map[:pins].map { |pin| pin.values_at(:kind, :label) }
    assert_equal %i[coordinates kind label], map[:pins].first.keys.sort
  end

  test "cleaners far from the property or without a point get no pin" do
    place(@property, COPACABANA)
    place(@cleaner, [-22.5, -43.185])

    map = MapPins.around_property(@property, location: nil, cleaners: User.cleaners)

    assert_equal [-43.185, -22.972], map[:coordinates]
    assert_equal "approximate_neighborhood", map[:precision]
    assert_empty map[:pins]
  end

  test "the radius is measured from the property's own neighborhood point, not from a far geocoded center" do
    place(@property, COPACABANA)
    place(@cleaner, [-22.975, -43.19])
    city_center = { coordinates: [-43.4, -22.8], precision: "approximate_city" }

    map = MapPins.around_property(@property, location: city_center, cleaners: User.cleaners)

    assert_equal ["Caio Cleaner"], map[:pins].pluck(:label)
    assert_equal city_center[:coordinates], map[:coordinates]
  end

  test "the host map is empty when the property has no location at all" do
    place(@cleaner, COPACABANA)

    assert_equal({}, MapPins.around_property(@property, location: nil, cleaners: User.cleaners))
  end

  test "the jobs map shows only the neighborhood point and the public title of each job" do
    place(@property, PRECISE)
    place(@cleaner, LEBLON)
    job_post = create_job_post

    map = MapPins.open_jobs([job_post], cleaner: @cleaner) { "2 bedrooms in Downtown" }

    assert_equal [-43.223, -22.984], map[:coordinates]
    assert_equal "cleaner", map[:marker]
    assert_equal [{ kind: "host", coordinates: [-43.185, -22.972], label: "2 bedrooms in Downtown" }], map[:pins]
  end

  test "the jobs map centers on the first job when the cleaner has no point, and is empty without any point" do
    job_post = create_job_post
    assert_equal({}, MapPins.open_jobs([job_post], cleaner: @cleaner) { "x" })

    place(@property, COPACABANA)
    map = MapPins.open_jobs([job_post], cleaner: @cleaner) { "x" }

    assert_equal [-43.185, -22.972], map[:coordinates]
    assert_nil map[:marker]
  end
end
