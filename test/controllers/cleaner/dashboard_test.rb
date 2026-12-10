require "test_helper"
require_relative "../../support/booking_test_helpers"

class CleanerDashboardTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "dashboard-host@example.test")
    @cleaner = create_user(:cleaner, "dashboard-cleaner@example.test", name: "Morgan Lee", price_per_cleaning: 150)
    @now = Time.zone.local(2030, 1, 7, 11)
  end

  test "shows the cleaner's day, pending requests and weekly completed value" do
    ongoing = schedule("Riverside Loft", @now.change(hour: 10, min: 30))
    start_on_scheduled_day(ongoing.accept!)
    ongoing.tasks.first.complete!
    today = schedule("City Studio", @now.change(hour: 14)).accept!
    upcoming = schedule("Park Apartment", @now + 2.days).accept!
    request = schedule("Garden Flat", @now + 1.day)
    schedule("Cancelled Flat", @now + 3.days).cancel!
    create_completed_jobs

    travel_to(@now) do
      sign_in @cleaner
      get cleaner_bookings_path

      assert_response :success
      assert_select ".sabai-metric", text: /Today’s jobs\s*2/
      assert_select ".sabai-metric", text: /Pending requests\s*1/
      assert_select ".sabai-metric", text: /Completed jobs\s*3/
      assert_select ".sabai-metric", text: /This week’s earnings\s*\$150\.00/
      assert_select "#today a[href='#{cleaner_booking_path(ongoing)}']", text: "Continue cleaning", count: 1
      assert_select "#today a[href='#{cleaner_booking_path(today)}']", count: 1
      assert_select "#today progress[value='1'][max='4']"
      assert_select "nav a[href='#{cleaner_bookings_path(anchor: 'requests')}']", text: /Requests/
      assert_select "#requests[tabindex='-1'] a[href='#{cleaner_booking_path(request)}']"
      assert_select "#upcoming a[href='#{cleaner_booking_path(upcoming)}']"
      assert_select "#history a", text: /Cancelled Flat/
      assert_schedule_summary
    end
  end

  test "shows an overdue cleaning as done even before the worker has run" do
    ongoing = schedule("Riverside Loft", @now - 1.day)
    start_on_scheduled_day(ongoing.accept!)
    travel_to(@now) do
      sign_in @cleaner
      get cleaner_bookings_path

      assert_response :success
      assert_select "#history a[href='#{cleaner_booking_path(ongoing)}']", text: /Cleaning Done/
      assert_select "#ongoing a[href='#{cleaner_booking_path(ongoing)}']", count: 0
      assert_select "#today a[href='#{cleaner_booking_path(ongoing)}']", count: 0
      assert_select ".sabai-metric", text: /Today’s jobs\s*0/
      assert_select "#requests", text: /no pending cleaning requests/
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
      assert_select ".sabai-metric", text: /Completed jobs\s*3/
      assert_select ".sabai-metric", text: /This week’s earnings\s*\$300\.00/
      assert_select "#completed a[href=?]", cleaner_booking_path(manual), text: /Cleaning Done/
      assert_select "#completed a[href=?]", cleaner_booking_path(automatic), text: /Cleaning Done/
    end
  end

  test "hides private booking details and leaves other cleaners' bookings out of the dashboard" do
    request = schedule("Garden Flat", @now + 1.day)
    other_cleaner = create_user(:cleaner, "dashboard-other@example.test")
    other_request = schedule("Private Assignment", @now + 1.day, cleaner: other_cleaner)

    sign_in @cleaner
    get cleaner_bookings_path

    assert_response :success
    assert_select "#requests a[href='#{cleaner_booking_path(request)}']", count: 1
    assert_select "a[href='#{cleaner_booking_path(other_request)}']", count: 0
    assert_not_includes response.body, other_request.property.name
    assert_not_includes response.body, request.property.address
    assert_not_includes response.body, request.property.access_instructions

    sign_out @cleaner
    sign_in other_cleaner
    get cleaner_bookings_path
    assert_response :success
    assert_select "#requests a[href='#{cleaner_booking_path(other_request)}']", count: 1
    assert_not_includes response.body, request.property.name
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
    assert_select ".cleaner-calendar time[datetime='2030-01-07'][aria-current='date'].cleaner-calendar-booked"
    assert_select ".cleaner-calendar time[datetime='2030-01-08'].cleaner-calendar-booked", count: 0
    assert_select ".cleaner-availability", text: /Mon.*8:00 AM.*6:00 PM/m
    assert_select "a[href='#{edit_cleaner_availability_path}']", text: "Manage availability"
  end
end
