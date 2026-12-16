require "test_helper"
require_relative "../../support/booking_test_helpers"

class CleanerJobHistoriesTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "history-host@example.test")
    @cleaner = create_user(:cleaner, "history-cleaner@example.test", price_per_cleaning: 150)
    @start = Time.zone.local(2030, 1, 7, 10)
  end

  test "lists terminal jobs by latest scheduled date and filters status within an inclusive period" do
    completed = finish(schedule("First Cleaning", @start).accept!)
    cancelled = schedule("Cancelled Cleaning", @start + 1.day)
    cancelled.cancel!
    declined = schedule("Declined Cleaning", @start + 2.days).decline!
    schedule("Open Request", @start + 2.days + 1.hour)
    schedule("Accepted Cleaning", @start + 3.days).accept!
    sign_in @cleaner

    get cleaner_job_history_path
    assert_response :success
    assert_equal [declined, cancelled, completed].map { |job| history_booking_path(job) }, result_links
    assert_select ".cleaner-row-date[datetime='2030-01-09']"
    assert_select ".cleaner-booking-cancelled .sabai-status-cancelled"
    assert_select ".sabai-status-completed", text: "Cleaning Done"

    dates = { from: "2030-01-08", to: "2030-01-09" }
    get cleaner_job_history_path, params: dates
    assert_equal [declined, cancelled].map { |job| history_booking_path(job, **dates) }, result_links

    get cleaner_job_history_path, params: { from: "2030-01-08", status: "cancelled" }
    assert_equal [history_booking_path(cancelled, from: "2030-01-08", status: "cancelled")], result_links

    get cleaner_job_history_path, params: { to: "2030-01-09", status: "declined" }
    assert_equal [history_booking_path(declined, to: "2030-01-09", status: "declined")], result_links

    get cleaner_job_history_path, params: { status: "completed" }
    assert_equal [history_booking_path(completed, status: "completed")], result_links
  end

  test "booking details link back to job history with the applied filters" do
    schedule("Declined Cleaning", @start).decline!
    sign_in @cleaner

    filters = { from: "2030-01-07", to: "2030-01-08", status: "declined" }
    [{}, filters].each do |history_filters|
      history_path = cleaner_job_history_path(history_filters)
      get history_path
      get result_links.first

      assert_response :success
      assert_select ".sabai-booking-footer a[href=?]", history_path, text: "Back to Job History"
      assert_select ".sabai-booking-footer a[href=?]", cleaner_requests_path, count: 0
    end
  end

  test "summarizes manual and automatic completions by completion date regardless of status filter" do
    late = finish(schedule("Early service", @start).accept!)
    late.update_column(:completed_at, (@start + 1.day).beginning_of_day)
    automatic = schedule("Automatic service", @start + 1.day).accept!
    travel_to(automatic.ends_at) { CompleteBookingJob.perform_now(automatic.id) }
    legacy = finish(schedule("Undated completion", @start + 2.days).accept!)
    legacy.update_column(:completed_at, nil)
    finish(schedule("Later completion", @start + 3.days).accept!)
    cancelled = schedule("Cancelled job", @start + 2.days + 2.hours)
    cancelled.cancel!
    schedule("Awaiting completion", @start + 2.days + 3.hours).accept!

    travel_to(@start + 5.days) do
      sign_in @cleaner
      filters = { from: "2030-01-08", to: "2030-01-09", status: "cancelled" }
      get cleaner_job_history_path, params: filters

      assert_response :success
      assert_equal [history_booking_path(cancelled, **filters)], result_links
      assert_select ".sabai-metric", text: /Total earnings\s*\$300\.00/
      assert_select ".sabai-metric", text: /Completed jobs\s*3/
    end
  end

  test "rejects invalid and reversed date ranges" do
    sign_in @cleaner

    get cleaner_job_history_path, params: { from: "2030-02-30" }
    assert_select "[role=alert]", text: "Enter a valid From or To date."
    assert_empty result_links

    get cleaner_job_history_path, params: { from: "2030-01-09", to: "2030-01-08" }
    assert_select "[role=alert]", text: "From must be on or before To."
    assert_empty result_links
  end

  test "requires a cleaner and scopes the history and earnings to that cleaner" do
    own = finish(schedule("My Cleaning", @start).accept!)
    other = create_user(:cleaner, "history-other@example.test")
    finish(schedule("Private Cleaning", @start, cleaner: other).accept!)
    get cleaner_job_history_path
    assert_redirected_to new_user_session_path

    sign_in @host
    get cleaner_job_history_path
    assert_redirected_to root_path
    sign_out @host

    sign_in create_user(:admin, "history-admin@example.test")
    get cleaner_job_history_path
    assert_redirected_to root_path

    sign_in @cleaner
    get cleaner_job_history_path, params: { cleaner_id: other.id }
    assert_response :success
    assert_equal [history_booking_path(own)], result_links
    assert_select ".sabai-metric", text: /Total earnings\s*\$150\.00/
    assert_not_includes response.body, "Private Cleaning"
    assert_select "#workspace-navigation a[aria-current=page]", text: "Job History"
  end

  test "links to job history from the cleaner sidebar, past jobs and weekly earnings" do
    jobs = 6.times.map { |i| schedule("Job #{i}", @start + i.days).decline! }

    travel_to(@start) do
      sign_in @cleaner
      get cleaner_bookings_path
      assert_response :success
      assert_select "#workspace-navigation a[href=?] + a[href=?]",
                    cleaner_jobs_path, cleaner_job_history_path, text: "Job History"
      assert_select "#history a[href=?]", cleaner_job_history_path, text: "View all"
      recent_links = css_select("#history .sabai-booking-row").map { |row| row["href"] }
      assert_equal jobs.last(3).reverse.map { |job| cleaner_booking_path(job) }, recent_links
      assert_select ".sabai-metric a[href=?]", cleaner_job_history_path(from: "2030-01-07", to: "2030-01-13"),
                    text: "This week’s earnings"

      get cleaner_job_history_path
      assert_equal 6, result_links.size
    end
  end

  private

  def history_booking_path(booking, **filters)
    cleaner_booking_path(booking, from: "job_history", history_filters: filters)
  end

  def schedule(name, start, cleaner: @cleaner)
    create_availability(cleaner, start.wday) unless cleaner.availabilities.exists?(wday: start.wday)
    property = create_property(@host, name: name)
    request_booking(host: @host, cleaner: cleaner, property: property, starts_at: start, ends_at: start + 1.hour)
  end

  def finish(job)
    travel_to(job.starts_at) do
      job.start!
      job.tasks.each(&:complete!)
      job.complete!
    end
    job
  end

  def result_links
    css_select("ul[aria-label='Job history results'] .sabai-booking-row").map { |row| row["href"] }
  end
end
