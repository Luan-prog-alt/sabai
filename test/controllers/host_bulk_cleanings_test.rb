require "test_helper"
require_relative "../support/booking_test_helpers"

class HostBulkCleaningsTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "bulk-host@example.test")
    @property = create_property(@host)
    @cleaner = create_user(:cleaner, "bulk-cleaner@example.test", price_per_cleaning: 125)
    @other_cleaner = create_user(:cleaner, "bulk-cleaner-two@example.test", price_per_cleaning: 180)
    @starts = (ScheduleClock.today + 2).in_time_zone + 10.hours
    [@cleaner, @other_cleaner].each { |cleaner| create_availability(cleaner, @starts.wday) }
    sign_in @host
  end

  test "individual search renders its request form with the bulk summary hidden" do
    get new_host_property_booking_path(@property), params: {
      starts_at: @starts.iso8601, ends_at: (@starts + 1.hour).iso8601
    }

    assert_response :success
    assert_select ".sabai-booking-summary form#cleaning-request textarea[name='booking[note]']", count: 1
    assert_select "form[data-bulk-cleaning-target='bulkForm'][hidden]", count: 1
    assert_select "form form", count: 0
  end

  test "creates independent pending requests at server prices and allows adjoining periods" do
    periods = [entry(@cleaner, @starts, note: "Kitchen"),
               entry(@other_cleaner, @starts + 1.hour, note: "Living room"), entry(@cleaner, @starts + 2.hours)]
    assert_difference("Booking.count", 3) { send_bulk(periods) }

    assert_response :success
    assert_equal host_bookings_path(anchor: "cleanings"), response.parsed_body["location"]
    bookings = @property.bookings.order(:starts_at)
    assert_equal [125, 180, 125], bookings.pluck(:price)
    assert_equal ["Kitchen", "Living room", nil], bookings.pluck(:note)
    assert_equal %w[pending pending pending], bookings.pluck(:status)
    assert_equal([4, 4, 4], bookings.map { |booking| booking.tasks.count })
  end

  test "availability is scoped to one slot with independently selectable cards" do
    get availability_host_property_bookings_path(@property),
        params: { slot: "3", starts_at: @starts.iso8601, ends_at: (@starts + 1.hour).iso8601 }

    assert_response :success
    assert_select "[data-available-count='2']"
    assert_select "input[type=radio][name=cleaner_slot_3]", count: 2
    assert_select "input[form=cleaning-request]", count: 0
  end

  test "individual and per-slot searches offer only complete profiles for the selected period" do
    @other_cleaner.update!(neighborhoods: " , ")
    period = { starts_at: @starts.iso8601, ends_at: (@starts + 1.hour).iso8601 }
    get new_host_property_booking_path(@property)
    assert_response :success
    assert_select ".sabai-cleaner-radio", count: 0

    get new_host_property_booking_path(@property), params: period
    assert_response :success
    assert_select ".sabai-cleaner-radio", count: 1
    assert_select ".sabai-cleaner-radio[value=?]", @cleaner.id.to_s

    get availability_host_property_bookings_path(@property), params: period.merge(slot: "0")
    assert_response :success
    assert_select "input[name=cleaner_slot_0]", count: 1
    assert_select "input[name=cleaner_slot_0][value=?]", @cleaner.id.to_s
  end

  test "rolls back earlier bookings and tasks when the final cleaner is no longer available" do
    other_property = create_property(@host, name: "Other property")
    taken_at = @starts + 2.hours
    request_booking(host: @host, cleaner: @other_cleaner, property: other_property,
                    starts_at: taken_at, ends_at: taken_at + 1.hour).accept!

    assert_no_difference(["Booking.count", "Task.count"]) do
      send_bulk([entry(@cleaner, @starts), entry(@other_cleaner, taken_at)])
    end

    assert_response :unprocessable_entity
    assert_equal 1, response.parsed_body["index"]
    assert_match(/available|confirmed/i, response.parsed_body["message"])
  end

  test "rejects duplicates, overlaps across cleaners, and more than ten periods" do
    same_period = [entry(@cleaner, @starts), entry(@cleaner, @starts)]
    different_cleaner = [entry(@cleaner, @starts), entry(@other_cleaner, @starts + 30.minutes)]
    oversized = Array.new(11) { entry(@cleaner, @starts) }
    [same_period, different_cleaner, oversized].each do |rows|
      assert_no_difference("Booking.count") { send_bulk(rows) }
      assert_response :unprocessable_entity
    end
  end

  test "an incomplete cleaner in the second period rolls back the whole batch" do
    @other_cleaner.update!(neighborhoods: nil)
    assert_no_difference(["Booking.count", "Task.count"]) do
      send_bulk([entry(@cleaner, @starts), entry(@other_cleaner, @starts + 1.hour)])
    end
    assert_response :unprocessable_entity
    assert_equal 1, response.parsed_body["index"]
    assert_includes response.parsed_body["message"], "must have a complete professional profile"
  end

  test "another host cannot search or request bulk cleanings for the property" do
    outsider = create_user(:host, "bulk-outsider@example.test")
    sign_in outsider
    assert_no_difference("Booking.count") do
      send_bulk([entry(@cleaner, @starts), entry(@other_cleaner, @starts + 1.hour)])
    end
    assert_response :not_found
    sign_in outsider
    get availability_host_property_bookings_path(@property), params: { slot: "0" }
    assert_response :not_found
  end

  private

  def entry(cleaner, starts_at, note: nil)
    { cleaner_id: cleaner.id, starts_at: starts_at.iso8601, ends_at: (starts_at + 1.hour).iso8601, note: note,
      price: 1 }
  end

  def send_bulk(entries)
    post bulk_host_property_bookings_path(@property), params: { cleanings: entries }, as: :json
  end
end
