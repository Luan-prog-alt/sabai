require "test_helper"
require_relative "../../support/booking_test_helpers"

class CleanerSchedulesTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "schedule-host@example.test")
    @cleaner = create_user(:cleaner, "schedule-cleaner@example.test", price_per_cleaning: 150)
    @property = create_property(@host, name: "Riverside Loft", access_instructions: "Test lockbox code")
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
    book(@start + 3.hours)
    book(@start + 4.hours).decline!
    book(@start + 5.hours).cancel!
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
    assert_select "a[href=?]", cleaner_booking_path(later)
    assert_select "a[href=?]", confirmation_cleaner_booking_path(later)
    assert_not_includes response.body, @property.address
    assert_not_includes response.body, @property.access_instructions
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

  test "the chosen candidate sees the booking from the job board as soon as the host hires" do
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

  private

  def book(starts_at)
    request_booking(host: @host, cleaner: @cleaner, property: @property,
                    starts_at: starts_at, ends_at: starts_at + 1.hour)
  end

  def day_booking_ids(date)
    css_select("#day-#{date} [data-booking-id]").map { |node| node["data-booking-id"].to_i }
  end
end
