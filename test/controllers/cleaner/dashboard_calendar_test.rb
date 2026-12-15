require "test_helper"
require_relative "../../support/booking_test_helpers"

class CleanerDashboardCalendarTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "dashboard-host@example.test")
    @cleaner = create_user(:cleaner, "dashboard-cleaner@example.test", name: "Morgan Lee", price_per_cleaning: 150)
    @now = Time.zone.local(2030, 1, 7, 11)
  end

  test "navigates months and opens the specific job or all jobs for a day" do
    start = (@now + 1.month).change(hour: 9)
    day = start.to_date
    schedule("Morning Cleaning", start, address: "100 Morning Street").accept!
    second = schedule("Midday Cleaning", start + 2.hours, address: "200 Midday Avenue").accept!
    schedule("Afternoon Cleaning", start + 4.hours, address: "300 Afternoon Road").accept!
    schedule("Pending Cleaning", start + 3.hours, address: "400 Pending Lane")

    travel_to(@now) do
      sign_in @cleaner
      get cleaner_bookings_path
      assert_select "#calendar-heading", text: "January 2030"
      assert_select ".cleaner-calendar-job", count: 0
      assert_select "a[aria-label='Next month'][href=?]", cleaner_bookings_path(calendar_date: day.beginning_of_month)

      get cleaner_bookings_path(calendar_date: day.beginning_of_month),
          headers: { "Turbo-Frame" => "cleaner-overview-calendar" }
      assert_response :success
      assert_select "turbo-frame#cleaner-overview-calendar #calendar-heading", text: "February 2030"
      assert_select ".cleaner-calendar-nav a[href=?]", cleaner_bookings_path(calendar_date: @now.to_date), text: "Today"
      assert_select ".cleaner-calendar-legend li", count: 3
      job_path = cleaner_schedule_path(date: day, anchor: "booking_#{second.id}")
      assert_select ".cleaner-calendar-job[data-turbo-frame='_top'][href=?]", job_path, text: "200 Midday Avenue"
      assert_select ".cleaner-calendar-job", count: 2
      assert_not_includes response.body, "400 Pending Lane"
      assert_select ".cleaner-calendar-more[href=?]", cleaner_schedule_path(date: day, anchor: "day-#{day}"), text: "+1"

      get job_path
      assert_response :success
      assert_select "#day-#{day} #booking_#{second.id}"
      assert_select "#day-#{day} .cleaner-schedule-booking", count: 3

      get cleaner_bookings_path(calendar_date: "2030-02-31")
      assert_select "#calendar-heading", text: "January 2030"
    end
  end

  private

  def schedule(name, starts_at, cleaner: @cleaner, address: "100 Main Street")
    create_availability(cleaner, starts_at.wday) unless cleaner.availabilities.exists?(wday: starts_at.wday)
    property = create_property(@host, name: name, address: address, access_instructions: "Test lockbox instructions")
    request_booking(host: @host, cleaner: cleaner, property: property,
                    starts_at: starts_at, ends_at: starts_at + 1.hour)
  end
end
