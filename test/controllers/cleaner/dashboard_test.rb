require "test_helper"
require_relative "../../support/booking_test_helpers"

class CleanerDashboardTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "dashboard-host@example.test")
    @cleaner = create_user(:cleaner, "dashboard-cleaner@example.test", name: "Morgan Lee", price_per_cleaning: 150)
    @now = Time.zone.local(2030, 1, 7, 11)
  end

  test "shows today's jobs and counts only the cleaner's future confirmed jobs" do
    ongoing = schedule("Riverside Loft", @now.change(hour: 10, min: 30))
    start_on_scheduled_day(ongoing.accept!)
    ongoing.tasks.first.complete!
    today = schedule("City Studio", @now.change(hour: 14)).accept!
    upcoming = schedule("Park Apartment", @now + 2.days).accept!
    request = schedule("Garden Flat", @now + 1.day)
    cancelled = schedule("Cancelled Flat", @now + 3.days)
    cancelled.cancel!
    other_cleaner = create_user(:cleaner, "other-upcoming@example.test")
    schedule("Other Cleaner Flat", @now + 2.days, cleaner: other_cleaner).accept!
    create_completed_jobs

    travel_to(@now) do
      sign_in @cleaner
      get cleaner_bookings_path

      assert_response :success
      assert_select ".sabai-metric", text: /Today’s jobs\s*2/ do
        assert_select "a[href=?]", cleaner_schedule_path(date: @now.to_date), text: "Today’s jobs"
      end
      assert_select ".sabai-metric", text: /Pending requests\s*1/ do
        assert_select "a[href=?]", cleaner_requests_path, text: "Pending requests"
      end
      assert_select ".sabai-metric", text: /Upcoming jobs\s*1/ do
        assert_select "i[aria-hidden=true] svg"
        assert_select "a[href=?]", cleaner_schedule_path(date: upcoming.starts_at.to_date, view: "month"),
                      text: "Upcoming jobs"
      end
      assert_select ".sabai-metric dt", text: "Completed jobs", count: 0
      assert_select ".sabai-metric", text: /This week’s earnings\s*\$150\.00/
      assert_select "#today a[href='#{cleaner_booking_path(ongoing)}']", text: "Continue cleaning", count: 1
      assert_select "#today a[href='#{cleaner_booking_path(today)}']", count: 1
      assert_select "#today progress[value='1'][max='4']"
      assert_select "nav a[href='#{cleaner_requests_path}']", text: /Requests/
      assert_select "#requests, #upcoming", count: 0
      assert_select "a[href=?]", cleaner_booking_path(request), count: 0
      assert_select "a[href=?]", cleaner_booking_path(upcoming), count: 0
      assert_select "#history a.cleaner-booking-cancelled[href=?]", cleaner_booking_path(cancelled),
                    text: /Jan\s*10\s*Thu.*Cancelled Flat.*Cancelled.*\$150\.00/m
      assert_select "#completed .sabai-booking-row", count: 3
      assert_schedule_summary
    end
  end

  test "the dashboard guides an incomplete cleaner to their profile until it is complete" do
    @cleaner.update!(price_per_cleaning: 0, neighborhoods: nil)
    sign_in @cleaner
    get cleaner_bookings_path
    assert_select "main p", text: /price greater than zero and add at least one neighborhood/ do
      assert_select "a[href=?]", edit_cleaner_profile_path, text: "My profile"
    end

    get cleaner_schedule_path
    assert_response :success
    get edit_cleaner_profile_path
    assert_select "main p", text: /Separate neighborhoods with commas. Your bio is optional/
    patch cleaner_profile_path, params: { user: { price_per_cleaning: 100, neighborhoods: "Centro" } }
    assert_redirected_to edit_cleaner_profile_path

    get cleaner_bookings_path
    assert_response :success
    assert_select "main p", text: /To receive new cleaning requests/, count: 0
  end

  test "shows an overdue cleaning as done even before the worker has run" do
    ongoing = schedule("Riverside Loft", @now - 1.day)
    start_on_scheduled_day(ongoing.accept!)
    day = ongoing.starts_at.to_date
    travel_to(@now) do
      sign_in @cleaner
      get cleaner_bookings_path

      assert_response :success
      assert_select "#history a[href='#{cleaner_booking_path(ongoing)}']", text: /Cleaning Done/
      assert_select "#ongoing a[href='#{cleaner_booking_path(ongoing)}']", count: 0
      assert_select "#today a[href='#{cleaner_booking_path(ongoing)}']", count: 0
      assert_select ".sabai-metric", text: /Today’s jobs\s*0/
      assert_select ".sabai-metric", text: /Upcoming jobs\s*0/ do
        assert_select "a[href=?]", cleaner_schedule_path(date: @now.to_date, view: "month"), text: "Upcoming jobs"
      end
      assert_select ".cleaner-calendar-job.cleaner-calendar-completed[href=?]",
                    cleaner_schedule_path(date: day, anchor: "booking_#{ongoing.id}"), text: "Riverside Loft"

      get cleaner_schedule_path(date: day, view: "month")
      assert_select ".cleaner-month-event", text: /Riverside Loft/
    end
  end

  test "navigates months and opens the specific job or all jobs for a day" do
    start = (@now + 1.month).change(hour: 9)
    day = start.to_date
    schedule("Morning Cleaning", start).accept!
    second = schedule("Midday Cleaning", start + 2.hours).accept!
    schedule("Afternoon Cleaning", start + 4.hours).accept!
    schedule("Pending Cleaning", start + 3.hours)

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
      assert_select ".cleaner-calendar-job[data-turbo-frame='_top'][href=?]", job_path, text: "Midday Cleaning"
      assert_select ".cleaner-calendar-job", count: 2
      assert_select ".cleaner-calendar-more[href=?]", cleaner_schedule_path(date: day, anchor: "day-#{day}"), text: "+1"

      get job_path
      assert_response :success
      assert_select "#day-#{day} #booking_#{second.id}"
      assert_select "#day-#{day} .cleaner-schedule-booking", count: 3

      get cleaner_bookings_path(calendar_date: "2030-02-31")
      assert_select "#calendar-heading", text: "January 2030"
    end
  end

  test "opens the month of the next confirmed job and counts only direct pending requests" do
    schedule("Later Cleaning", @now + 2.months).accept!
    next_job = schedule("Next Cleaning", @now + 1.month).accept!
    direct_request = schedule("Direct Request", @now + 1.day)
    job_board_booking = schedule("Job Board Booking", @now + 2.days)
    JobPost.create!(booking: job_board_booking, property: job_board_booking.property,
                    starts_at: job_board_booking.starts_at, ends_at: job_board_booking.ends_at, suggested_price: 150)

    travel_to(@now) do
      sign_in @cleaner
      get cleaner_bookings_path

      assert_response :success
      assert_select ".sabai-metric", text: /Pending requests\s*1/
      upcoming_path = cleaner_schedule_path(date: next_job.starts_at.to_date, view: "month")
      assert_select ".sabai-metric", text: /Upcoming jobs\s*2/ do
        assert_select "a[href=?]", upcoming_path, text: "Upcoming jobs"
      end

      get cleaner_requests_path
      assert_select ".cleaner-request-filters a[aria-current=page]", text: "Pending (1)"
      assert_select ".cleaner-request-card a[href=?]", cleaner_booking_path(direct_request)
      assert_select ".cleaner-request-card", count: 1

      get upcoming_path
      assert_select "#schedule-period-heading", text: "February 2030"
      assert_select ".cleaner-month-event", text: /Next Cleaning/
    end
  end

  test "weekly earnings count manual and automatic completions only in the current week" do
    manual = schedule("Manual Cleaning", @now.change(hour: 8)).accept!
    automatic = schedule("Automatic Cleaning", @now.change(hour: 9)).accept!
    previous = schedule("Previous Week", @now - 1.week).accept!
    travel_to(manual.starts_at) { finish(manual) }
    travel_to(automatic.ends_at) { CompleteBookingJob.perform_now(automatic.id) }
    travel_to(previous.ends_at) { CompleteBookingJob.perform_now(previous.id) }

    travel_to(@now) do
      sign_in @cleaner
      get cleaner_bookings_path

      assert_response :success
      assert_select "#completed .sabai-booking-row", count: 3
      assert_select ".sabai-metric", text: /This week’s earnings\s*\$300\.00/
      assert_select "#completed a[href=?]", cleaner_booking_path(manual), text: /Cleaning Done/
      assert_select "#completed a[href=?]", cleaner_booking_path(automatic), text: /Cleaning Done/
    end
  end

  test "hides private booking details and leaves other cleaners' bookings out of the dashboard" do
    booking = schedule("Garden Flat", @now).accept!
    other_cleaner = create_user(:cleaner, "dashboard-other@example.test")
    other_booking = schedule("Private Assignment", @now, cleaner: other_cleaner).accept!

    travel_to(@now) do
      sign_in @cleaner
      get cleaner_bookings_path

      assert_response :success
      assert_select "#today a[href=?]", cleaner_booking_path(booking)
      assert_select "a[href=?]", cleaner_booking_path(other_booking), count: 0
      assert_not_includes response.body, other_booking.property.name
      assert_not_includes response.body, booking.property.address
      assert_not_includes response.body, booking.property.access_instructions

      sign_out @cleaner
      sign_in other_cleaner
      get cleaner_bookings_path
      assert_response :success
      assert_select "#today a[href=?]", cleaner_booking_path(other_booking)
      assert_not_includes response.body, booking.property.name
    end
  end

  test "requires authentication and the cleaner role" do
    get cleaner_bookings_path
    assert_redirected_to new_user_session_path

    sign_in @host
    get cleaner_bookings_path
    assert_redirected_to root_path
  end

  private

  def schedule(name, starts_at, cleaner: @cleaner)
    create_availability(cleaner, starts_at.wday) unless cleaner.availabilities.exists?(wday: starts_at.wday)
    property = create_property(@host, name: name, access_instructions: "Test lockbox instructions")
    request_booking(host: @host, cleaner: cleaner, property: property,
                    starts_at: starts_at, ends_at: starts_at + 1.hour)
  end

  def finish(booking)
    booking.start!
    booking.tasks.each(&:complete!)
    booking.complete!
  end

  def create_completed_jobs
    previous = schedule("Old Studio", @now - 3.days).accept!
    current = schedule("Harbor Loft", @now.change(hour: 8)).accept!
    undated = schedule("Legacy Studio", @now - 4.days).accept!
    travel_to(undated.starts_at) { finish(undated) }
    undated.update_column(:completed_at, nil)
    travel_to(previous.starts_at) { finish(previous) }
    travel_to(current.starts_at) { finish(current) }
  end

  def assert_schedule_summary
    assert_select ".cleaner-calendar a[aria-current='date'] time[datetime='2030-01-07']"
    assert_select ".cleaner-calendar-job.cleaner-calendar-in_progress", text: "Riverside Loft"
    assert_select ".cleaner-calendar-job.cleaner-calendar-completed", text: "Harbor Loft"
    assert_select ".cleaner-calendar-job.cleaner-calendar-accepted", text: "Park Apartment"
    assert_select ".cleaner-calendar-job", text: "Garden Flat", count: 0
    assert_select ".cleaner-availability", text: /Mon.*8:00 AM.*6:00 PM/m
    assert_select "a[href='#{edit_cleaner_availability_path}']", text: "Manage availability"
  end
end
