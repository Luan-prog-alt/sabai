require "test_helper"
require_relative "../support/booking_test_helpers"

class HostCalendarsTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "calendar@example.test")
    @other = create_user(:host, "other@example.test")
    @cleaner = create_user(:cleaner, "calendar-cleaner@example.test", price_per_cleaning: 110)
    @studio = create_property(@host, name: "Calendar Studio")
    @loft = create_property(@host, name: "Calendar Loft")
    @foreign = create_property(@other, name: "Private Apartment")
    @date = ScheduleClock.today.next_month.beginning_of_month + 10
  end

  test "renders continuous bars, event indicators and monthly navigation" do
    stay = create_stay(@studio, @date - 8, 15, @date, 11)
    create_stay(@studio, @date, 15, @date + 3, 12)
    create_stay(@studio, @date + 3, 9, @date + 5, 11)
    create_stay(@loft, @date - 2, 15, @date + 2, 11)
    @loft.reservations.create!(check_in_at: hour(@date + 2, 12) + 30.minutes,
                               check_out_at: hour(@date + 4, 11))
    sign_in @host

    assert_no_difference("Booking.count") { get host_calendar_path(date: @date) }

    assert_response :success
    assert_select ".sabai-sidebar a[href=?][aria-current=page]", host_calendar_path, text: "Calendar"
    assert_select "a[aria-label='Previous month'][href=?]", host_calendar_path(date: @date.prev_month)
    assert_select "a[href=?]", host_calendar_path(date: ScheduleClock.today), text: "Today"
    assert_select "a[aria-label='Next month'][href=?]", host_calendar_path(date: @date.next_month)
    assert_select ".host-calendar-stay.continues-before[data-reservation-id=?]", stay.id.to_s, minimum: 1
    assert_select ".host-calendar-marker[title='Turnover']"
    assert_select ".host-calendar-marker[title='Conflict']", minimum: 2
    assert_select ".host-calendar-marker[title='Cleaning']", minimum: 1
    assert_select "#calendar-day", text: /4h/

    get host_calendar_path(date: @date + 2)
    assert_select "#calendar-day", text: /Turnover conflict/
    assert_select "#calendar-day", text: /1h 30min/
  end

  test "filters properties without reassigning colors or exposing other hosts' bookings" do
    create_stay(@studio, @date - 2, 15, @date, 10)
    stay = create_stay(@loft, @date - 2, 15, @date + 1, 11)
    create_stay(@foreign, @date - 2, 15, @date, 10)
    create_availability(@cleaner, @date.wday)
    booking = request_booking(host: @host, cleaner: @cleaner, property: @studio,
                              starts_at: hour(@date, 11), ends_at: hour(@date, 13)).accept!
    foreign = request_booking(host: @other, cleaner: @cleaner, property: @foreign,
                              starts_at: hour(@date, 14), ends_at: hour(@date, 16)).accept!
    sign_in @host

    get host_calendar_path(date: @date)
    assert_response :success
    color = css_select(".host-calendar-stay[data-reservation-id='#{stay.id}']").first["data-property-color"]
    assert_select "#calendar-day a[href=?]", host_booking_path(booking)
    assert_select "#calendar-day a[href=?]", host_booking_path(foreign), count: 0
    assert_select "#calendar-day", text: /Cleaning scheduled/
    assert_select ".host-calendar-date.is-selected .host-calendar-marker[title=Cleaning]", count: 0
    assert_not_includes response.body, @foreign.name

    get host_calendar_path(date: @date, property_ids: [@loft.id]), headers: { "Turbo-Frame" => "host-calendar-results" }
    assert_response :success
    assert_select ".host-calendar-stay[data-property-color=?]", color
    assert_select ".host-calendar-date[aria-label*='Calendar Studio']", count: 0
    assert_select "#calendar-day a[href=?]", host_booking_path(booking), count: 0

    get host_calendar_path(date: @date, property_ids: [@loft.id, @foreign.id])
    assert_response :not_found
  end

  test "shows empty states and rejects roles outside Host" do
    sign_in @host
    get host_calendar_path(date: "not-a-date")
    assert_response :success
    assert_select ".host-calendar-no-properties", text: "No reservations in this calendar period."
    assert_select "#host-calendar-month", text: ScheduleClock.today.strftime("%B %Y")

    get host_calendar_path(property_ids: [""])
    assert_select ".host-calendar-no-properties", text: "No properties selected."

    sign_in @cleaner
    get host_calendar_path
    assert_redirected_to root_path
    sign_out @cleaner
    get host_calendar_path
    assert_redirected_to new_user_session_path
  end

  test "shows the operational deficit without a reservation overlap" do
    create_stay(@studio, @date - 2, 15, @date, 13)
    create_stay(@studio, @date, 15, @date + 1, 11)
    sign_in @host

    get host_calendar_path(date: @date)

    assert_select ".host-calendar-date.is-selected .host-calendar-marker[title=Conflict]", count: 1
    assert_select "#calendar-day .host-calendar-conflict", count: 1, text: /Turnover conflict/
    assert_select "#calendar-day", text: /Checkout 13:00.*Next check-in .*15:00/m
    assert_select "#calendar-day", text: /Available 2h.*Required 2h 30min.*Deficit 30min/m
    assert_select "#calendar-day", text: /Reservation conflict/, count: 0
  end

  test "flags early or unsafe confirmed bookings and accepts both boundary times" do
    create_stay(@studio, @date - 2, 15, @date, 11)
    create_stay(@studio, @date, 15, @date + 1, 11)
    create_availability(@cleaner, @date.wday)
    sign_in @host

    [[10.hours, 12.hours, /Starts before checkout/],
     [12.hours, 14.hours + 45.minutes, /Ends after the safe limit.*14:30/m],
     [11.hours, 14.hours + 30.minutes, nil]].each do |starts, ends, problem|
      day = @date.in_time_zone
      booking = request_booking(host: @host, cleaner: @cleaner, property: @studio,
                                starts_at: day + starts, ends_at: day + ends).accept!
      get host_calendar_path(date: @date)
      assert_response :success
      assert_select "#calendar-day a[href=?]", host_booking_path(booking), count: 1
      if problem
        assert_select "#calendar-day .host-calendar-conflict", count: 1, text: /Cleaning conflict/
        assert_select "#calendar-day", text: problem
      else
        assert_select "#calendar-day .host-calendar-conflict", count: 0
        assert_select "#calendar-day", text: /Cleaning scheduled/
      end
      booking.cancel!
    end
  end

  test "associates an overnight cleaning window with a check-in beyond the visible grid" do
    checkout = @date.end_of_month
    checkin = checkout.end_of_week(:monday) + 2
    create_stay(@loft, checkout - 2, 15, checkout, 13)
    create_stay(@loft, checkin, 15, checkin + 1, 11)
    cleaning_day = checkout + 1
    create_availability(@cleaner, cleaning_day.wday)
    booking = request_booking(host: @host, cleaner: @cleaner, property: @loft,
                              starts_at: hour(cleaning_day, 11), ends_at: hour(cleaning_day, 13)).accept!
    sign_in @host

    get host_calendar_path(date: checkout)

    assert_response :success
    assert_select "#calendar-day", text: /Next check-in #{checkin.strftime('%b %-d')}, 15:00/
    assert_select "#calendar-day a[href=?]", host_booking_path(booking), text: "Cleaning scheduled"
    assert_select "#calendar-day .host-calendar-conflict", count: 0
  end

  private

  def hour(date, hour)
    date.in_time_zone + hour.hours
  end

  def create_stay(property, from, from_hour, until_date, until_hour)
    property.reservations.create!(check_in_at: hour(from, from_hour), check_out_at: hour(until_date, until_hour))
  end
end
