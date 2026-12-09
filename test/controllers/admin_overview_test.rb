require "test_helper"
require_relative "../support/booking_test_helpers"

class AdminOverviewTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "host@example.test")
    @cleaner = create_user(:cleaner, "cleaner@example.test", price_per_cleaning: 125)
    @property = create_property(@host)
    @starts_at = Time.zone.local(2030, 1, 7, 10)
    create_availability(@cleaner, @starts_at.wday)
    sign_in create_user(:admin, "admin@example.test")
  end

  test "the overview shows the platform totals" do
    get admin_root_path

    assert_response :success
    assert_metric "Hosts", 1
    assert_metric "Cleaners", 1
    assert_metric "Properties", 1
    assert_select "h2", text: "0 bookings by status"
  end

  test "the numbers follow the database" do
    request_booking(host: @host, cleaner: @cleaner, property: @property,
                    starts_at: @starts_at, ends_at: @starts_at + 2.hours)
    create_user(:cleaner, "second-cleaner@example.test")

    get admin_root_path

    assert_metric "Cleaners", 2
    assert_metric "Pending", 1
    assert_metric "Completed", 0
    assert_select "h2", text: "1 booking by status"
    assert_select "a[href=?]", admin_bookings_path, text: "View all bookings"
  end

  private

  def assert_metric(label, value)
    tile = css_select(".sabai-metric").find { |node| node.at("dt").text == label }

    assert tile, "metric #{label.inspect} is not on the page"
    assert_equal value.to_s, tile.at("dd").text
  end
end
