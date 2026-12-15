require "test_helper"
require_relative "../../support/job_board_test_helpers"
require_relative "../../support/area_test_helpers"

class CleanerJobFiltersTest < ActionDispatch::IntegrationTest
  include JobBoardTestHelpers
  include AreaTestHelpers

  setup do
    setup_job_board
    place(@cleaner, LEBLON)
    place(@property, LEBLON)
    sign_in @cleaner
  end

  test "maximum distance includes its boundary and excludes jobs without measured distance" do
    near = create_job_post
    far = create_job_post(property: copacabana_property)
    unknown = create_job_post(property: create_property(@host, neighborhood: "Unmapped"))

    find_jobs(max_distance: 0)
    assert_equal job_links(near), open_job_links
    assert_select "#max_distance[value='0']"

    find_jobs(max_distance: 4)
    assert_equal job_links(near, far), open_job_links

    find_jobs
    assert_equal job_links(near, far, unknown), open_job_links
    assert_select "p", text: "Jobs without a mapped neighborhood appear only in the list."
  end

  test "a cleaner without a mapped area can browse jobs and gets a specific distance filter message" do
    job = create_job_post
    @cleaner.update!(neighborhoods: "Unmapped area")

    find_jobs
    assert_equal job_links(job), open_job_links

    find_jobs(max_distance: 4)
    assert_empty open_job_links
    assert_select ".sabai-empty", text: /Distance is unavailable for your area/
  end

  test "minimum price uses the host's suggestion and includes the minimum" do
    create_job_post(suggested_price: 99)
    matching = create_job_post(suggested_price: 100)
    apply_to(matching, @cleaner, 80)

    find_jobs(min_price: 100)
    assert_equal job_links(matching), open_job_links
    assert_select "#min_price[value='100']"
    assert_select "#job-result-count", text: "1 job found"
  end

  test "cleaning date matches the scheduled day" do
    create_job_post
    matching = job_next_day

    find_jobs(cleaning_date: matching.starts_at.to_date.iso8601)
    assert_equal job_links(matching), open_job_links
    assert_select "#cleaning_date[value=?]", matching.starts_at.to_date.iso8601
  end

  test "application status uses only the cleaner's own application and allows a withdrawn application to be resent" do
    pending = create_job_post
    apply_to(pending, @cleaner, 90)
    available = create_job_post
    apply_to(available, @rival, 90)
    withdrawn = create_job_post
    apply_to(withdrawn, @cleaner, 90).withdraw!
    rejected = create_job_post
    apply_to(rejected, @cleaner, 90).reject!(notify: false)

    find_jobs(application_status: "pending")
    assert_equal job_links(pending), open_job_links
    assert_select "#application_status option[selected][value=pending]", text: "Awaiting host approval"
    assert_select "#open-jobs .job-application-status", text: "Awaiting host approval"

    find_jobs(application_status: "available", sort: "date")
    assert_equal job_links(available, withdrawn), open_job_links
    assert_select "#open-jobs .job-application-status", text: "Application withdrawn", count: 1

    find_jobs
    assert_equal job_links(pending, available, withdrawn, rejected).sort, open_job_links.sort
  end

  test "Available still requires a complete profile and a free slot that fits the weekly schedule" do
    create_job_post
    later = create_job_post(starts_at: @starts_at + 2.hours, ends_at: @starts_at + 4.hours)
    create_job_post(starts_at: @starts_at + 6.hours, ends_at: @starts_at + 8.hours)
    booking = request_booking(host: @host, cleaner: @cleaner, property: @property,
                              starts_at: @starts_at, ends_at: @starts_at + 2.hours)
    booking.accept!

    find_jobs(application_status: "available")
    assert_equal job_links(later), open_job_links

    @cleaner.update!(price_per_cleaning: 0)
    find_jobs(application_status: "available")
    assert_empty open_job_links
  end

  test "sorts by proximity by default, or by highest price or earliest date" do
    near = create_job_post(starts_at: @starts_at + 3.hours, ends_at: @starts_at + 5.hours, suggested_price: 110)
    far = create_job_post(property: copacabana_property, suggested_price: 100)
    unknown = job_next_day(property: create_property(@host, neighborhood: "Unmapped"), suggested_price: 150)

    find_jobs
    assert_equal job_links(near, far, unknown), open_job_links
    assert_select "#open-jobs-order"

    find_jobs(sort: "price")
    assert_equal job_links(unknown, near, far), open_job_links
    assert_select "#sort option[selected][value=price]", text: "Highest price"
    assert_select "#open-jobs-order", count: 0

    find_jobs(sort: "date")
    assert_equal job_links(far, near, unknown), open_job_links
  end

  test "combined filters apply equally to cards and the map URL" do
    matching = create_job_post(suggested_price: 125)
    apply_to(matching, @cleaner, 90)
    apply_to(create_job_post(property: copacabana_property, suggested_price: 125), @cleaner, 90)
    apply_to(create_job_post(suggested_price: 90), @cleaner, 90)
    apply_to(job_next_day(suggested_price: 125), @cleaner, 90)
    create_job_post(suggested_price: 125)

    with_public_token do
      filters = { max_distance: 0, min_price: 120, cleaning_date: @starts_at.to_date.iso8601,
                  application_status: "pending", sort: "price" }
      find_jobs(**filters)
      assert_equal job_links(matching), open_job_links
      assert_select "#job-result-count", text: "1 job found"
      assert_select "#job-filters[method=get][aria-label=?]", "Filter open jobs"

      map_url = css_select("[data-property-map-url-value]").sole["data-property-map-url-value"]
      assert_equal cleaner_jobs_path(format: :json, **filters), map_url
      get map_url
      assert_response :success
      assert_equal ["2 bedrooms in Downtown"], response.parsed_body.fetch("pins").pluck("label")
      assert_equal "no-store", response.headers["Cache-Control"]
    end
  end

  test "empty results can be cleared and do not remove past applications" do
    open_job = create_job_post
    closed_job = create_job_post
    apply_to(closed_job, @cleaner, 90)
    closed_job.cancel!

    find_jobs(min_price: 500, application_status: "pending")
    assert_empty open_job_links
    assert_select "#job-result-count", text: "0 jobs found"
    assert_select ".sabai-empty", text: "No jobs match these filters."
    assert_select "#past-applications a[href=?]", cleaner_job_path(closed_job)
    assert_select "#past-applications .job-application-status", text: "Application rejected"

    clear_link = css_select("#job-filters a").sole
    assert_equal "Clear filters", clear_link.text
    assert_equal cleaner_jobs_path, clear_link["href"]
    get clear_link["href"]
    assert_equal job_links(open_job), open_job_links
    assert_select "#past-applications a[href=?]", cleaner_job_path(closed_job)
  end

  test "invalid filter values leave the defaults in place" do
    job = create_job_post

    find_jobs(max_distance: -1, min_price: [200], cleaning_date: "2026-02-30", application_status: "other", sort: "other")
    assert_equal job_links(job), open_job_links
  end

  test "availability and application queries do not increase with the number of results" do
    create_job_post
    initial = job_search_query_count
    3.times do |index|
      start = @starts_at + (index + 1).hours
      create_job_post(starts_at: start, ends_at: start + 2.hours)
    end

    assert_equal initial, job_search_query_count
    assert_select "#job-result-count", text: "4 jobs found"
  end

  private

  def find_jobs(**filters)
    get cleaner_jobs_path, params: filters
    assert_response :success
  end

  def job_links(*jobs)
    jobs.map { |job| cleaner_job_path(job) }
  end

  def open_job_links
    css_select("#open-jobs article a").pluck(:href)
  end

  def copacabana_property
    place(create_property(@host, neighborhood: "Copacabana"), COPACABANA)
  end

  def job_next_day(**attributes)
    start = @starts_at + 1.day
    [@cleaner, @rival].each { |cleaner| create_availability(cleaner, start.wday) }
    create_job_post(starts_at: start, ends_at: start + 2.hours, **attributes)
  end

  def with_public_token
    previous = ENV["MAPBOX_PUBLIC_TOKEN"]
    ENV["MAPBOX_PUBLIC_TOKEN"] = "pk.test-token"
    yield
  ensure
    ENV["MAPBOX_PUBLIC_TOKEN"] = previous
  end

  def job_search_query_count
    queries = []
    observer = lambda do |*args|
      sql = args.last[:sql]
      queries << sql if sql.match?(/\ASELECT.*(?:FROM|JOIN) "(?:availabilities|bookings|job_applications)"/)
    end
    ActiveSupport::Notifications.subscribed(observer, "sql.active_record") { find_jobs }
    queries.size
  end
end
