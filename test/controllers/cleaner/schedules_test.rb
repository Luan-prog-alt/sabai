require "test_helper"
require_relative "../../support/booking_test_helpers"

class CleanerSchedulesTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "schedule-host@example.test")
    @cleaner = create_user(:cleaner, "schedule-cleaner@example.test", price_per_cleaning: 150)
    @property = create_property(@host, name: "Riverside Loft",
                                address: "Rua Modelo, 250, ap 502",
                                neighborhood: "Ipanema",
                                access_instructions: "Test lockbox code")
    @start = Time.zone.local(2030, 1, 8, 10)
    create_availability(@cleaner, @start.wday)
  end

  test "the agenda groups by service day, sorts by start time and shows only scheduled statuses" do
    later = book(@start).accept!
    earlier = book(@start - 2.hours).accept!
    start_on_scheduled_day(earlier)
    completed = book(@start + 2.hours).accept!
    start_on_scheduled_day(completed)
    completed.tasks.each(&:complete!)
    completed.complete!
    pending_property = create_property(@host, name: "Pending Flat",
                                       address: "Rua Pendente, 9101, ap 11",
                                       neighborhood: "Botafogo",
                                       access_instructions: "Pending lockbox")
    declined_property = create_property(@host, name: "Declined Flat",
                                        address: "Rua Recusada, 9202, ap 22",
                                        neighborhood: "Flamengo",
                                        access_instructions: "Declined lockbox")
    cancelled_property = create_property(@host, name: "Cancelled Flat",
                                         address: "Rua Cancelada, 9303, ap 33",
                                         neighborhood: "Lapa",
                                         access_instructions: "Cancelled lockbox")
    book(@start + 3.hours, property: pending_property)
    book(@start + 4.hours, property: declined_property).decline!
    book(@start + 5.hours, property: cancelled_property).cancel!
    create_availability(@cleaner, (@start + 1.day).wday)
    tomorrow = book(@start + 1.day).accept!

    sign_in @cleaner
    get cleaner_schedule_path(date: @start.to_date)

    assert_response :success
    assert_equal [earlier, later, completed].map(&:id), day_booking_ids(@start.to_date)
    assert_equal [tomorrow.id], day_booking_ids(@start.to_date + 1)
    assert_select ".cleaner-week-header", text: /4 cleanings this week/
    assert_select ".cleaner-week-day.is-selected", text: /Tue\s*8/
    assert_select ".cleaner-booked-dot", count: 2
    assert_select ".sabai-booking-status", text: "In progress", count: 1
    assert_select ".sabai-booking-status", text: "Cleaning Done", count: 1
    assert_select ".cleaner-booking-property a[href=?]", cleaner_booking_path(later, schedule_view: "week"),
                  text: "Rua Modelo, 250"
    assert_select ".cleaner-booking-property p", text: "Ipanema"
    assert_select "a[href=?][aria-label=?]", confirmation_cleaner_booking_path(later),
                  "View confirmation for Rua Modelo, 250"
    [
      "ap 502", "Test lockbox code", "Riverside Loft",
      "Rua Pendente", "9101", "Pending lockbox",
      "Rua Recusada", "9202", "Declined lockbox",
      "Rua Cancelada", "9303", "Cancelled lockbox"
    ].each do |forbidden|
      assert_not_includes response.body, forbidden
    end
  end

  test "selects the local date even when the stored UTC date differs" do
    Time.use_zone("Hawaii") do
      start = Time.zone.local(2030, 1, 8, 16)
      booking = book(start).accept!
      assert_not_equal start.utc.to_date, start.to_date

      sign_in @cleaner
      get cleaner_schedule_path(date: start.to_date)

      assert_response :success
      assert_equal [booking.id], day_booking_ids(start.to_date)
      assert_select "time[datetime=?]", start.iso8601, text: "4:00 PM"
    end
  end

  test "selects days and navigates to earlier and later weeks with an empty state" do
    past = book(@start - 1.week).accept!
    future = book(@start + 1.week).accept!
    day = @start.to_date

    travel_to(@start) do
      sign_in @cleaner
      get cleaner_schedule_path
      assert_select ".cleaner-week-day[aria-current=date].is-selected"
      assert_select "#day-#{day} .sabai-empty", text: "No cleanings scheduled for this day."
      assert_select "a[aria-label=?][href=?]", "Previous week", cleaner_schedule_path(date: day - 7)
      assert_select "a[aria-label=?][href=?]", "Next week", cleaner_schedule_path(date: day + 7)
      assert_select "a[href=?]", cleaner_schedule_path(date: day + 1, anchor: "day-#{day + 1}")

      get cleaner_schedule_path(date: day - 7)
      assert_equal [past.id], day_booking_ids(day - 7)
      get cleaner_schedule_path(date: day + 7)
      assert_equal [future.id], day_booking_ids(day + 7)
      get cleaner_schedule_path(date: day + 1)
      assert_select "#day-#{day + 1} .sabai-empty"
      get cleaner_schedule_path(date: "2030-02-31")
      assert_select ".cleaner-week-day[aria-current=date].is-selected"
    end
  end

  test "month view shows real scheduled bookings for this cleaner and lists the selected day" do
    selected = book(@start).accept!
    later = book(@start + 2.weeks).accept!
    book(@start + 3.hours)
    book(@start + 5.weeks).accept!
    other = create_user(:cleaner, "other-month-schedule@example.test")
    create_availability(other, @start.wday)
    foreign = request_booking(host: @host, cleaner: other, property: @property,
                              starts_at: @start + 2.hours, ends_at: @start + 3.hours).accept!

    sign_in @cleaner
    day = @start.to_date
    get cleaner_schedule_path(date: day, view: "month")

    assert_response :success
    assert_select ".cleaner-schedule-views a[aria-current=page]", text: "Month"
    assert_select "#schedule-period-heading", text: "January 2030"
    assert_select ".cleaner-week-header p", text: "2 cleanings this month"
    assert_select ".cleaner-month-event", text: /10:00 AM.*Rua Modelo, 250/m, count: 2
    assert_select ".cleaner-booking-property a[href=?]", cleaner_booking_path(selected, schedule_view: "month"),
                  text: "Rua Modelo, 250"
    assert_select ".cleaner-booking-property p", text: "Ipanema"
    assert_not_includes response.body, "ap 502"
    assert_not_includes response.body, "Test lockbox code"
    assert_not_includes response.body, "Riverside Loft"
    assert_select "a[aria-label=?][href=?]", "Previous month", cleaner_schedule_path(date: day.prev_month, view: "month")
    assert_select "a[aria-label=?][href=?]", "Next month", cleaner_schedule_path(date: day.next_month, view: "month")
    assert_select "a[href=?]", cleaner_schedule_path(date: later.starts_at.to_date, view: "month", anchor: "day-#{later.starts_at.to_date}")
    assert_equal [selected.id], day_booking_ids(day)
    assert_empty day_booking_ids(later.starts_at.to_date)
    assert_select "a[href=?]", confirmation_cleaner_booking_path(foreign), count: 0

    get cleaner_schedule_path(date: later.starts_at.to_date, view: "month")
    assert_equal [later.id], day_booking_ids(later.starts_at.to_date)
  end

  test "past week bookings remain available in the collapsible history" do
    past = book(@start).accept!
    day = @start.to_date

    travel_to(@start + 1.day) do
      sign_in @cleaner
      get cleaner_schedule_path

      assert_select "details.cleaner-past-cleanings summary", text: "Past cleanings"
      assert_select "details.cleaner-past-cleanings #day-#{day} a[href=?]", confirmation_cleaner_booking_path(past)
      get cleaner_schedule_path(date: day)
      assert_equal [past.id], day_booking_ids(day)
      assert_select "details.cleaner-past-cleanings #day-#{day}", count: 0
    end
  end

  test "the chosen candidate sees the booking from the job board as soon as the host hires" do
    @property.update!(check_out_minute: @start.hour * 60)
    travel_to(@start - 1.day) do
      job = JobPost.create!(property: @property, starts_at: @start, ends_at: @start + 90.minutes, suggested_price: 110)
      application = JobApplication.submit!(job_post: job, cleaner: @cleaner, proposed_price: 120)
      sign_in @cleaner
      get cleaner_schedule_path(date: @start.to_date)
      assert_empty day_booking_ids(@start.to_date)
      sign_out @cleaner

      sign_in @host
      patch hire_application_host_job_post_path(job, application_id: application.id)
      booking = job.reload.booking
      assert_redirected_to host_booking_path(booking)
      sign_out @host

      sign_in @cleaner
      get cleaner_schedule_path(date: @start.to_date)
      assert_equal [booking.id], day_booking_ids(@start.to_date)
      assert_select ".cleaner-schedule-booking strong", text: "$120.00"
      assert_select ".cleaner-booking-time", text: /1 hr 30 min/
    end
  end

  test "requires a cleaner session and scopes the page to the assigned cleaner" do
    accepted = book(@start).accept!
    get cleaner_schedule_path
    assert_redirected_to new_user_session_path

    sign_in @host
    get cleaner_schedule_path
    assert_redirected_to root_path
    sign_out @host

    other = create_user(:cleaner, "schedule-other@example.test")
    sign_in other
    get cleaner_schedule_path(date: @start.to_date)
    assert_response :success
    assert_empty day_booking_ids(@start.to_date)
    assert_select "a[href=?]", confirmation_cleaner_booking_path(accepted), count: 0
  end

  test "week and month views prioritize structured street and number, hide complements, and fall back safely on ambiguous legacy addresses" do
    structured_property = create_property(
      @host,
      name: "Flat 1",
      use_structured_address: true,
      country_code: "BR",
      postal_code: "22410002",
      state: "RJ",
      city: "Rio de Janeiro",
      neighborhood: "Ipanema",
      street: "Rua Visconde de Pirajá",
      street_number: "450",
      address_complement: "Apto 802",
      access_instructions: "Secret keypad 9999"
    )
    ambiguous_property = create_property(
      @host,
      name: "Ambiguous Flat",
      address: "Rua das Flores 120 apto 301",
      neighborhood: "Laranjeiras",
      access_instructions: "Ambiguous lockbox"
    )
    structured_booking = book(@start, property: structured_property).accept!
    ambiguous_booking = book(@start + 2.hours, property: ambiguous_property).accept!
    day = @start.to_date

    sign_in @cleaner

    %w[week month].each do |view|
      get cleaner_schedule_path(date: day, view: view)
      assert_response :success
      structured_path = cleaner_booking_path(structured_booking, schedule_view: view)
      assert_select ".cleaner-booking-property a[href=?]", structured_path, text: "Rua Visconde de Pirajá, 450"
      assert_select ".cleaner-booking-property a[href=?]", cleaner_booking_path(ambiguous_booking, schedule_view: view),
                    text: "Laranjeiras"
      ["Apto 802", "Secret keypad 9999", "Flat 1", "Rua das Flores", "apto 301", "Ambiguous lockbox"].each do |hidden|
        assert_not_includes response.body, hidden
      end
    end

    get cleaner_schedule_path(date: day, view: "month")
    assert_select ".cleaner-month-event", text: /Rua Visconde de Pirajá, 450/
    assert_select ".cleaner-month-event", text: /Laranjeiras/

    get cleaner_booking_path(structured_booking)
    assert_response :success
    assert_includes response.body, "Apto 802"
    assert_includes response.body, "Secret keypad 9999"
  end

  test "booking details link back to the schedule view they were opened from" do
    booking = book(@start).accept!
    day = @start.to_date
    sign_in @cleaner

    [nil, "month"].each do |view|
      get cleaner_schedule_path(date: day, view: view)
      get css_select("#booking_#{booking.id} h3 a").first["href"]

      assert_response :success
      assert_select ".sabai-overview-return a", text: /Back to Overview/
      return_path = cleaner_schedule_path(date: day, view: view, anchor: "day-#{day}")
      assert_select ".sabai-booking-footer a[href=?]", return_path, text: "Back to My Schedule"
      assert_select ".sabai-booking-footer a[href=?]", cleaner_requests_path, count: 0
    end

    get cleaner_booking_path(booking)
    assert_select ".sabai-booking-footer a[href=?]", cleaner_requests_path, text: "Back to requests"
  end

  private

  def book(starts_at, property: @property)
    request_booking(host: @host, cleaner: @cleaner, property: property,
                    starts_at: starts_at, ends_at: starts_at + 1.hour)
  end

  def day_booking_ids(date)
    css_select("#day-#{date} [data-booking-id]").map { |node| node["data-booking-id"].to_i }
  end
end
