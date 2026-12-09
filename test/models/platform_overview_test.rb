require "test_helper"
require_relative "../support/booking_test_helpers"

class PlatformOverviewTest < ActiveSupport::TestCase
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "host@example.test")
    @cleaner = create_user(:cleaner, "cleaner@example.test", price_per_cleaning: 125)
    @property = create_property(@host)
    @starts_at = Time.zone.local(2030, 1, 7, 10)
    create_availability(@cleaner, @starts_at.wday)
  end

  test "counts come from the relations it receives" do
    create_user(:cleaner, "other-cleaner@example.test")
    create_user(:admin, "admin@example.test")
    create_property(@host, name: "Second apartment")
    request_booking(host: @host, cleaner: @cleaner, property: @property,
                    starts_at: @starts_at, ends_at: @starts_at + 2.hours)

    overview = PlatformOverview.new(users: User.all, properties: Property.all, bookings: Booking.all)

    assert_equal 1, overview.hosts_count
    assert_equal 2, overview.cleaners_count
    assert_equal 2, overview.properties_count
    assert_equal 1, overview.bookings_count
  end

  test "bookings by status lists every status, zeros included" do
    request_booking(host: @host, cleaner: @cleaner, property: @property,
                    starts_at: @starts_at, ends_at: @starts_at + 2.hours)
    accepted = request_booking(host: @host, cleaner: @cleaner, property: @property,
                               starts_at: @starts_at + 1.week, ends_at: @starts_at + 1.week + 2.hours)
    accepted.accept!

    by_status = PlatformOverview.new(users: User.all, properties: Property.all, bookings: Booking.all)
                                .bookings_by_status

    assert_equal Booking.statuses.keys, by_status.keys
    assert_equal 1, by_status["pending"]
    assert_equal 1, by_status["accepted"]
    assert_equal 0, by_status["completed"]
  end

  test "an empty scope gives zeros, so nothing leaks past the policy" do
    overview = PlatformOverview.new(users: User.none, properties: Property.none, bookings: Booking.none)

    assert_equal 0, overview.hosts_count
    assert_equal 0, overview.properties_count
    assert_equal [0], overview.bookings_by_status.values.uniq
  end
end
