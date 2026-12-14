require "test_helper"
require_relative "../support/job_board_test_helpers"
require_relative "../support/area_test_helpers"

class MapPinsPrivacyTest < ActionDispatch::IntegrationTest
  include JobBoardTestHelpers
  include AreaTestHelpers

  AREA = [-43.185, -22.972].freeze
  PRIVATE_FRAGMENTS = ["100 Main Street", "Keypad", "1234", "Sunset Loft", "@example.test"].freeze

  setup do
    setup_job_board
    place(@cleaner, [-22.975, -43.19])
    place(@rival, COPACABANA)
  end

  test "the host map lists nearby cleaners by name and approximate point only" do
    place(create_user(:cleaner, "inactive@example.test", name: "Ines Inactive", active: false), COPACABANA)
    place(create_user(:host, "neighbor@example.test", name: "Nuno Neighbor"), COPACABANA)
    sign_in @host

    map = with_area_lookup { get_json new_host_property_booking_path(@property, format: :json) }

    assert_equal "host", map["marker"]
    assert_equal ["Rita Rival", "Caio Cleaner"], map["pins"].pluck("label")
    assert_equal [%w[coordinates kind label]], map["pins"].map { |pin| pin.keys.sort }.uniq
    assert_no_match(/@example\.test/, response.body)
    assert_equal "no-store", response.headers["Cache-Control"]
  end

  test "with a period the host map only shows cleaners available for it" do
    sign_in @host
    @rival.availabilities.destroy_all
    period = { cleaning_date: @starts_at.to_date.iso8601, start_time: "11:00", end_time: "13:00" }

    map = with_area_lookup { get_json new_host_property_booking_path(@property, period.merge(format: :json)) }

    assert_equal ["Caio Cleaner"], map["pins"].pluck("label")
  end

  test "a host cannot load the cleaners map of another host's property" do
    other_host = create_user(:host, "other-pins-host@example.test")
    sign_in other_host

    with_area_lookup { get new_host_property_booking_path(@property, format: :json) }

    assert_response :not_found
  end

  test "nearby incomplete cleaners are excluded from host pins with and without a period" do
    @rival.update!(price_per_cleaning: 0)
    sign_in @host
    period = { starts_at: @starts_at.iso8601, ends_at: (@starts_at + 2.hours).iso8601 }

    [{}, period].each do |filters|
      path = new_host_property_booking_path(@property, filters.merge(format: :json))
      map = with_area_lookup { get_json(path) }
      assert_equal ["Caio Cleaner"], map.fetch("pins").pluck("label")
    end
  end

  test "the jobs map gives the cleaner neighborhood points and public titles, never the address" do
    place(@property, [-22.9723456, -43.1854321])
    create_job_post
    sign_in @cleaner

    map = get_json cleaner_jobs_path(format: :json)

    assert_equal "cleaner", map["marker"]
    assert_equal [{ "kind" => "host", "coordinates" => AREA, "label" => "2 bedrooms in Downtown" }], map["pins"]
    PRIVATE_FRAGMENTS.each { |fragment| assert_not_includes response.body, fragment }
    assert_equal "no-store", response.headers["Cache-Control"]
  end

  test "the jobs map leaves out jobs that do not fit the cleaner and is closed to hosts and visitors" do
    place(@property, COPACABANA)
    create_job_post
    @cleaner.availabilities.destroy_all
    sign_in @cleaner
    assert_empty get_json(cleaner_jobs_path(format: :json))["pins"]
    sign_out @cleaner

    get cleaner_jobs_path(format: :json)
    assert_response :unauthorized

    sign_in @host
    get cleaner_jobs_path(format: :json)
    assert_response :redirect
  end

  test "an incomplete cleaner without availability or coordinates sees only public open job pins" do
    cleaner = create_user(:cleaner, "new-cleaner@example.test", neighborhoods: nil)
    place(@property, COPACABANA)
    create_job_post
    create_job_post.cancel!
    sign_in cleaner

    map = get_json cleaner_jobs_path(format: :json)
    assert_nil map["marker"]
    assert_equal [{ "kind" => "host", "coordinates" => AREA, "label" => "2 bedrooms in Downtown" }], map["pins"]
    PRIVATE_FRAGMENTS.each { |fragment| assert_not_includes response.body, fragment }
  end

  test "both pages render the map with its legend when a public token is configured" do
    with_public_token do
      sign_in @host
      get new_host_property_booking_path(@property, cleaning_date: @starts_at.to_date.iso8601, start_time: "11:00", end_time: "13:00")
      assert_select ".sabai-map-legend li", 2
      assert_select "[data-property-map-url-value*='starts_at=']"
      sign_out @host

      create_job_post
      sign_in @cleaner
      get cleaner_jobs_path
      assert_select "[data-property-map-url-value='#{cleaner_jobs_path(format: :json)}']"
      assert_select ".sabai-map-legend li", 2
    end
  end

  private

  def get_json(path)
    get path
    assert_response :success
    response.parsed_body
  end

  def with_area_lookup(&)
    with_map_lookup(->(_property, exact:) { { coordinates: AREA, precision: "approximate_neighborhood" } unless exact }, &)
  end

  def with_public_token
    previous = ENV.fetch("MAPBOX_PUBLIC_TOKEN", nil)
    ENV["MAPBOX_PUBLIC_TOKEN"] = "pk.test-token"
    yield
  ensure
    ENV["MAPBOX_PUBLIC_TOKEN"] = previous
  end
end
