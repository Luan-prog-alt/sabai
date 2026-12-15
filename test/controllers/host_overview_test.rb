require "test_helper"
require_relative "../support/booking_test_helpers"

class HostOverviewTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @today = Date.new(2030, 1, 29)
    travel_to(@today.in_time_zone + 8.hours)
    @host = create_user(:host, "overview@example.test")
    @cleaner = create_user(:cleaner, "overview-cleaner@example.test", price_per_cleaning: 110)
    @studio = create_property(@host, name: "Overview Studio")
    @loft = create_property(@host, name: "Overview Loft")
    other = create_user(:host, "outside-overview@example.test")
    @foreign_property = create_property(other, name: "Other Host Property")
    (0..6).each { |weekday| create_availability(@cleaner, weekday) }
    sign_in @host
  end

  test "shows seven days of operations across months and merges the related cleaning into its turnover" do
    checkout = @today + 5
    @studio.reservations.create!(check_in_at: @today.in_time_zone + 15.hours,
                                 check_out_at: checkout.in_time_zone + 11.hours)
    @studio.reservations.create!(check_in_at: checkout.in_time_zone + 14.hours,
                                 check_out_at: (@today + 8).in_time_zone + 11.hours)
    cleaning = booking_for(checkout, 11).accept!
    last_day = booking_for(@today + 6, 10).accept!
    later = booking_for(@today + 7, 10).accept!
    pending = booking_for(@today + 9, 10)
    foreign = booking_for(@today + 1, 10, property: @foreign_property).accept!

    get host_bookings_path(calendar_date: @today >> 2)

    assert_response :success
    assert_select ".host-overview-agenda", text: /Jan 29.*Feb 4/m
    assert_select ".host-overview-agenda li", count: 2
    assert_select ".host-overview-agenda-card", text: /Overview Studio.*11:00–12:00.*Accepted/m
    assert_select ".host-overview-agenda-property", text: "Overview Studio"
    assert_select ".host-overview-agenda-card", text: /100 Main Street/, count: 0
    assert_select ".host-overview-agenda-card", text: /Cleaning scheduled/, count: 0
    assert_select ".host-overview-agenda a[href=?]", host_booking_path(cleaning), count: 1
    assert_select ".host-overview-agenda a[href=?]", host_booking_path(last_day), count: 1
    assert_select ".host-overview-agenda a[href=?]", host_booking_path(later), count: 0
    assert_select ".host-overview-agenda a[href=?]", host_booking_path(foreign), count: 0
    assert_not_includes response.body, @foreign_property.name
    assert_select ".sabai-metric", text: /Today’s cleanings\s*0/
    assert_select ".sabai-metric", text: /Upcoming cleanings\s*3/
    assert_select ".sabai-metric", text: /Pending requests\s*1/
    assert_select ".sabai-metric", text: /Needs attention\s*0/
    assert_select "#cleanings a[href=?]", host_booking_path(pending)
  end

  test "filters the compact calendar with the shared bars and leaves the weekly agenda alone" do
    stay = @loft.reservations.create!(check_in_at: @today.in_time_zone + 15.hours,
                                      check_out_at: (@today + 4).in_time_zone + 11.hours)
    date = @today + 4
    filter = { calendar_date: date, calendar_property_id: @loft.id }
    get host_bookings_path(filter), headers: { "Turbo-Frame" => "overview-calendar" }

    assert_response :success
    assert_select "turbo-frame#overview-calendar"
    assert_select "a", text: "Open calendar", count: 0
    assert_select ".host-calendar-stay[data-reservation-id=?]", stay.id.to_s, minimum: 1
    assert_select ".host-calendar-date[href=?]",
                  host_calendar_path(date: date, property_id: @loft.id, anchor: "calendar-day")
    assert_select ".host-overview-agenda", count: 0

    get host_bookings_path(calendar_property_id: @foreign_property.id)
    assert_response :not_found
  end

  test "preserves the completed filter without displaying Completed or Properties as overview metrics" do
    completed = booking_for(@today + 1, 12).accept!
    older = booking_for(@today + 2, 12).accept!
    completed.update_columns(status: :completed, completed_at: Time.current)
    older.update_columns(status: :completed, completed_at: 1.month.ago)

    get host_bookings_path(filter: "completed")

    assert_response :success
    assert_equal ["Today’s cleanings", "Upcoming cleanings", "Pending requests", "Needs attention"],
                 css_select(".sabai-metrics .sabai-metric dt").map { |node| node.text.strip }
    assert_select ".sabai-metric dt", text: "Completed", count: 0
    assert_select ".sabai-metric dt", text: "Properties", count: 0
    assert_select "#cleanings a[href=?]", host_booking_path(completed)
    assert_select "#cleanings a[href=?]", host_booking_path(older), count: 0
  end

  test "separates today's cleanings including ongoing previous-day jobs from strictly future upcoming cleanings" do
    travel_to((@today - 1).in_time_zone + 15.hours)
    ongoing_from_yesterday = booking_for(@today - 1, 16, property: @loft).accept!
    travel_to(ongoing_from_yesterday.starts_at)
    ongoing_from_yesterday.start!

    travel_to(@today.in_time_zone + 7.hours)
    ended_today = booking_for(@today, 8, property: create_property(@host, name: "Early Studio")).accept!

    travel_to(@today.in_time_zone + 8.hours)
    ongoing_from_yesterday.update_columns(ends_at: @today.in_time_zone + 11.hours)
    today_accepted = booking_for(@today, 12, property: @studio).accept!
    tomorrow_accepted = booking_for(@today + 1, 10, property: @studio).accept!
    far_future_accepted = booking_for(@today + 12, 10, property: @loft).accept!
    booking_for(@today + 2, 10, property: @studio)

    travel_to(@today.in_time_zone + 10.hours)
    get host_bookings_path
    assert_response :success
    assert_select ".sabai-metric", text: /Today’s cleanings\s*2/
    assert_select ".sabai-metric", text: /Upcoming cleanings\s*2/
    assert_select ".sabai-metric", text: /Pending requests\s*1/
    assert_select ".sabai-metric.sabai-metric-tone-forest", text: /Needs attention\s*0/
    assert_select ".host-overview-agenda a[href=?]", host_booking_path(far_future_accepted), count: 0

    get host_bookings_path(filter: "today")
    assert_response :success
    assert_select "#cleanings h1", text: "Today’s cleanings"
    assert_select "#cleanings a[href=?]", host_booking_path(ongoing_from_yesterday)
    assert_select "#cleanings a[href=?]", host_booking_path(today_accepted)
    assert_select "#cleanings a[href=?]", host_booking_path(ended_today), count: 0
    assert_select "#cleanings a[href=?]", host_booking_path(tomorrow_accepted), count: 0

    get host_bookings_path(filter: "upcoming")
    assert_response :success
    assert_select "#cleanings h1", text: "Upcoming cleanings"
    assert_select "#cleanings a[href=?]", host_booking_path(tomorrow_accepted)
    assert_select "#cleanings a[href=?]", host_booking_path(far_future_accepted)
    assert_select "#cleanings a[href=?]", host_booking_path(today_accepted), count: 0
    assert_select "#cleanings a[href=?]", host_booking_path(ongoing_from_yesterday), count: 0
  end

  test "counts, deduplicates, scopes and resolves needs attention alerts including unbooked turnovers and start requests" do
    checkout = @today + 5
    add_turnover(@studio, checkout, checkin_hour: 15)
    add_turnover(@loft, checkout, checkin_hour: 12)
    cancelled_on_turnover = booking_for(checkout, 11, property: @studio)
    cancelled_on_turnover.cancel!

    standalone_cancelled = booking_for(@today + 2, 10, property: @studio)
    standalone_cancelled.cancel!

    past_checkout = @today - 4
    add_turnover(create_property(@host, name: "Past Property"), past_checkout, checkin_hour: 15)
    far_checkout = @today + 9
    add_turnover(create_property(@host, name: "Far Property"), far_checkout, checkin_hour: 15)
    add_turnover(@foreign_property, checkout, checkin_hour: 12)

    start_request_property = create_property(@host, name: "Start Request Studio")
    start_request_booking = booking_for(@today, 14, property: start_request_property).accept!
    sign_out @host
    sign_in @cleaner
    patch start_cleaner_booking_path(start_request_booking)
    sign_out @cleaner
    sign_in @host

    get host_bookings_path(filter: "attention")
    assert_response :success
    assert_select ".sabai-metric.sabai-metric-tone-danger", text: /Needs attention\s*3/
    assert_select "#cleanings h1", text: "Needs attention"
    assert_select "#cleanings .host-overview-agenda-item", count: 3
    assert_select "#cleanings .host-overview-agenda-card", text: /Overview Studio.*Cleaning needed/m
    assert_select "#cleanings .host-overview-agenda-card", text: /Overview Loft.*Turnover conflict/m
    assert_select "#cleanings .host-overview-agenda-card[href=?]", host_booking_path(start_request_booking),
                  text: /Start Request Studio.*Cleaning start request/m
    assert_select "#cleanings a[href=?]", host_booking_path(standalone_cancelled), count: 0
    assert_select "#cleanings", text: /Past Property/, count: 0
    assert_select "#cleanings", text: /Far Property/, count: 0
    assert_not_includes response.body, @foreign_property.name

    request_id = start_request_booking.reload.latest_cleaning_start_request.id
    patch approve_start_host_booking_path(start_request_booking, request_id: request_id)
    assert_redirected_to host_booking_path(start_request_booking)

    booking_for(checkout, 11, property: @studio).accept!

    get host_bookings_path(filter: "attention")
    assert_response :success
    assert_select ".sabai-metric.sabai-metric-tone-danger", text: /Needs attention\s*1/
    assert_select "#cleanings .host-overview-agenda-item", count: 1
    assert_select "#cleanings .host-overview-agenda-card", text: /Overview Loft.*Turnover conflict/m

    @loft.reservations.destroy_all
    get host_bookings_path(filter: "attention")
    assert_response :success
    assert_select ".sabai-metric.sabai-metric-tone-forest", text: /Needs attention\s*0/
    assert_select "#cleanings .sabai-empty", text: /No operational issues/
  end

  test "routes an unbooked turnover to Find cleaners and an operational conflict to the calendar" do
    checkout = @today + 1
    add_turnover(@studio, checkout, checkin_hour: 15)
    add_turnover(@loft, checkout, checkin_hour: 12)
    get host_bookings_path

    search = new_host_property_booking_path(
      @studio, starts_at: "#{checkout}T11:00", ends_at: "#{checkout}T13:00"
    )
    assert_select ".host-overview-agenda-card[href=?]", search,
                  text: /No cleaner assigned.*Same-day turnover.*Cleaning needed/m
    conflict = host_calendar_path(date: checkout, property_id: @loft.id, anchor: "calendar-day")
    assert_select ".host-overview-agenda-card[href=?]", conflict, text: /Turnover conflict/

    get search
    assert_response :success
    assert_select "input[name=starts_at][value=?]", "#{checkout}T11:00"
    assert_select "input[name=ends_at][value=?]", "#{checkout}T13:00"
  end

  test "lists individually selectable related bookings and retains conflict as the primary destination" do
    checkout = @today + 1
    add_turnover(@studio, checkout, checkin_hour: 16)
    accepted = booking_for(checkout, 11).accept!
    pending = booking_for(checkout, 13)
    get host_bookings_path

    assert_select ".host-overview-agenda-item details summary", text: /2 cleanings/
    assert_select ".host-overview-booking-options a[href=?]", host_booking_path(accepted)
    assert_select ".host-overview-booking-options a[href=?]", host_booking_path(pending)

    accepted.cancel!
    booking_for(checkout, 10).accept!
    get host_bookings_path

    conflict = host_calendar_path(date: checkout, property_id: @studio.id, anchor: "calendar-day")
    assert_select ".host-overview-agenda-card[href=?]", conflict, text: /Cleaning conflict/
    assert_select ".host-overview-booking-options a[href=?]", host_booking_path(pending)
  end

  test "formats a long cleaning window in days, hours and minutes" do
    day = @today.in_time_zone
    @studio.reservations.create!(check_in_at: day - 1.day + 15.hours, check_out_at: day + 1.day + 9.hours + 30.minutes)
    @studio.reservations.create!(check_in_at: day + 3.days + 15.hours, check_out_at: day + 8.days + 11.hours)

    get host_bookings_path

    assert_select ".host-overview-agenda-time", text: "2d 5h 30min available"
  end

  test "updates host agenda, compact calendar and turbo frame across pending, accepted, cancelled and declined transitions" do
    checkout = @today + 2
    @studio.reservations.create!(check_in_at: @today.in_time_zone + 15.hours,
                                 check_out_at: checkout.in_time_zone + 11.hours)
    booking = booking_for(checkout, 11)
    declined = booking_for(@today + 3, 10, property: @loft)

    get host_bookings_path
    assert_response :success
    assert_select ".sabai-metric", text: /Upcoming cleanings\s*0/
    assert_select ".sabai-metric", text: /Pending requests\s*2/
    assert_select ".host-overview-agenda-card", text: /Overview Studio.*Cleaning needed/m
    assert_select ".host-overview-calendar .host-calendar-marker.host-calendar-event-cleaning", minimum: 1
    assert_select ".host-overview-calendar .host-calendar-marker.host-calendar-event-cleaning_scheduled", count: 0

    sign_out @host
    sign_in @cleaner
    patch accept_cleaner_booking_path(booking)
    patch decline_cleaner_booking_path(declined)
    sign_out @cleaner
    sign_in @host

    get host_bookings_path
    assert_response :success
    assert_select ".sabai-metric", text: /Upcoming cleanings\s*1/
    assert_select ".sabai-metric", text: /Pending requests\s*0/
    assert_select ".host-overview-agenda-card", text: /Overview Studio.*Accepted/m
    assert_select ".host-overview-agenda a[href=?]", host_booking_path(declined), count: 0

    get host_bookings_path(calendar_date: checkout), headers: { "Turbo-Frame" => "overview-calendar" }
    assert_response :success
    assert_select "turbo-frame#overview-calendar .host-calendar-marker.host-calendar-event-cleaning_scheduled",
                  minimum: 1
    assert_select "turbo-frame#overview-calendar .host-calendar-marker.host-calendar-event-cleaning", count: 0

    patch cancel_host_booking_path(booking)
    assert_redirected_to host_booking_path(booking)

    get host_bookings_path
    assert_response :success
    assert_select ".sabai-metric", text: /Upcoming cleanings\s*0/
    assert_select ".host-overview-agenda a[href=?]", host_booking_path(booking), count: 0
    assert_select ".host-overview-agenda-card", text: /Overview Studio.*Cleaning needed/m

    get host_bookings_path(calendar_date: checkout), headers: { "Turbo-Frame" => "overview-calendar" }
    assert_response :success
    assert_select "turbo-frame#overview-calendar .host-calendar-marker.host-calendar-event-cleaning", minimum: 1
    assert_select "turbo-frame#overview-calendar .host-calendar-marker.host-calendar-event-cleaning_scheduled", count: 0
  end

  private

  def add_turnover(property, checkout, checkin_hour:)
    day = checkout.in_time_zone
    property.reservations.create!(check_in_at: day - 1.day + 14.hours, check_out_at: day + 11.hours)
    property.reservations.create!(check_in_at: day + checkin_hour.hours, check_out_at: day + 2.days + 11.hours)
  end

  def booking_for(day, hour, property: @studio)
    starts = day.in_time_zone + hour.hours
    request_booking(host: property.user, cleaner: @cleaner, property: property, starts_at: starts,
                    ends_at: starts + 1.hour)
  end
end
