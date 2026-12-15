require "test_helper"
require_relative "../support/booking_test_helpers"

class HostTurnoverNavigationTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "turnover-navigation-host@example.test")
    @cleaner = create_user(:cleaner, "turnover-navigation-cleaner@example.test")
    7.times { |wday| create_availability(@cleaner, wday) }
    @property = create_property(
      @host, name: "Copacabana Studio", cleaning_duration_minutes: 90, cleaning_buffer_minutes: 30
    )
    @date = ScheduleClock.today + 5.days
    day = @date.in_time_zone
    @property.reservations.create!(check_in_at: day - 1.day + 15.hours, check_out_at: day + 13.hours)
    @property.reservations.create!(check_in_at: day + 15.hours, check_out_at: day + 2.days + 11.hours)
    request_booking(host: @host, cleaner: @cleaner, property: @property,
                    starts_at: day + 13.hours, ends_at: day + 14.hours + 45.minutes).accept!
  end

  test "assistant conflict action prefills the property and exact safe cleaning window" do
    sign_in @host
    route = AssistantRouter::Route.new(intent: "turnover_conflicts", timeframe: "upcoming", date: nil,
                                       start_time: nil, end_time: nil, property: nil, selection: nil)
    card = AssistantDesk.new(@host).card(route)
    search_path = card.links.find { |label, _| label == "Find available Cleaners for Copacabana Studio" }.last

    assert_no_difference("Booking.count") { get search_path }

    assert_response :success
    assert_select "select[name='search_property_id'] option[selected][value='#{@property.id}']"
    assert_select "input[name='cleaning_date'][value='#{@date.iso8601}']"
    assert_select "input[name='start_time'][value='13:00']"
    assert_select "input[name='end_time'][value='14:30']"
    assert_select "input[name='starts_at'][value='#{@date.iso8601}T13:00']"
    assert_select "input[name='ends_at'][value='#{@date.iso8601}T14:30']"
    assert_select "input[name='start_time'][disabled]", count: 0
    assert_select "input[name='end_time'][disabled]", count: 0
  end

  test "short safe window keeps the turnover warning without prefilling invalid times" do
    @property.update!(cleaning_duration_minutes: 120)
    sign_in @host
    route = AssistantRouter::Route.new(intent: "turnover_conflicts", timeframe: "upcoming", date: nil,
                                       start_time: nil, end_time: nil, property: nil, selection: nil)
    card = AssistantDesk.new(@host).card(route)
    search_path = card.links.find { |label, _| label == "Find available Cleaners for Copacabana Studio" }.last

    assert_includes card.lines.first, "short by 30min"
    assert_includes card.lines.first, "No safe cleaning time can be prefilled for this turnover."
    assert_equal new_host_property_booking_path(@property, cleaning_date: @date, prefill: 1), search_path
    assert_no_difference("Booking.count") { get search_path }

    assert_response :success
    assert_select "select[name='search_property_id'] option[selected][value='#{@property.id}']"
    assert_select "input[name='cleaning_date'][value='#{@date.iso8601}']"
    assert_select "input[name='start_time']:not([value])"
    assert_select "input[name='end_time']:not([value])"
    assert_select "input[name='start_time'][disabled]", count: 0
    assert_select "input[name='end_time'][disabled]", count: 0
    assert_select "button[data-day='#{@date.iso8601}'].has-conflict"
    assert_select "template[data-schedule-details='#{@date.iso8601}']", text: /Safe cleaning window 13:00.*14:30/
  end
end
