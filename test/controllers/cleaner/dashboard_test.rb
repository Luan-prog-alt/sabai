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
    ongoing = schedule("Riverside Loft", @now.change(hour: 10, min: 30),
                       address: "Rua Rio, 10, ap 101", neighborhood: "Ipanema")
    start_on_scheduled_day(ongoing.accept!)
    ongoing.tasks.first.complete!
    today = schedule("City Studio", @now.change(hour: 14),
                     address: "Rua Cidade, 20", neighborhood: "Copacabana").accept!
    upcoming = schedule("Park Apartment", @now + 2.days,
                        address: "Rua Parque, 30", neighborhood: "Leblon").accept!
    request = schedule("Garden Flat", @now + 1.day,
                       address: "Rua Jardim, 40", neighborhood: "Botafogo")
    cancelled = schedule("Cancelled Flat", @now + 3.days,
                         address: "Rua Cancelada, 50", neighborhood: "Lapa")
    cancelled.cancel!
    declined = schedule("Declined Flat", @now + 4.days,
                        address: "Rua Recusada, 60", neighborhood: "Centro").decline!
    other_cleaner = create_user(:cleaner, "other-upcoming@example.test")
    schedule("Other Cleaner Flat", @now + 2.days, cleaner: other_cleaner,
             address: "Rua Outro, 99", neighborhood: "Gávea").accept!
    create_completed_jobs

    travel_to(@now) do
      sign_in @cleaner
      get cleaner_bookings_path

      assert_response :success
      assert_equal ["Today’s jobs", "Upcoming jobs", "Pending requests", "This week’s earnings"],
                   css_select(".sabai-metrics .sabai-metric dt").map { |node| node.text.strip }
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
      assert_select ".sabai-metric", text: /This week’s earnings\s*\$150\.00/ do
        earnings_week = @now.all_week
        assert_select "a[href=?]",
                      cleaner_job_history_path(from: earnings_week.begin.to_date, to: earnings_week.end.to_date),
                      text: "This week’s earnings"
      end
      assert_select "#today #featured-job-heading", text: "Rua Rio, 10"
      assert_select "#today a[href='#{cleaner_booking_path(ongoing)}']", text: "Continue cleaning", count: 1
      assert_select "#today a[href='#{cleaner_booking_path(today)}']", text: /Rua Cidade, 20.*Copacabana/m, count: 1
      assert_select "#today progress[value='1'][max='4']"
      assert_select "nav a[href='#{cleaner_requests_path}']", text: /Requests/
      assert_select "#requests, #upcoming", count: 0
      assert_select "#weekly-agenda a[href=?]", cleaner_booking_path(request), text: /Botafogo.*Pending request/m
      assert_select "#weekly-agenda a[href=?] .sabai-status-pending", cleaner_booking_path(request),
                    text: "Pending request"
      assert_select "#weekly-agenda-heading", text: "Weekly agenda"
      assert_select "#weekly-agenda header a[href=?]", cleaner_schedule_path, text: "View all"
      assert_select "#weekly-agenda .cleaner-week-range", text: /Jan 7.*Jan 13/m
      weekly_links = css_select("#weekly-agenda .sabai-booking-row").map { |row| row["href"] }
      assert_equal [ongoing, today, request, upcoming].map { |job| cleaner_booking_path(job) }, weekly_links
      assert_select "#history a.cleaner-booking-cancelled[href=?]", cleaner_booking_path(cancelled),
                    text: /Jan\s*10\s*Thu.*Lapa.*Cancelled.*\$150\.00/m
      assert_select "#history-heading", text: "Past jobs"
      assert_select "#history a[href=?]", cleaner_booking_path(declined), text: /Centro.*Declined/m
      assert_select "#history .sabai-status-completed", count: 1
      assert_not_includes response.body, "Rua Jardim"
      assert_not_includes response.body, "Rua Cancelada"
      assert_not_includes response.body, "Rua Recusada"
      assert_not_includes response.body, "ap 101"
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
                    cleaner_schedule_path(date: day, anchor: "booking_#{ongoing.id}"), text: "100 Main Street"

      get cleaner_schedule_path(date: day, view: "month")
      assert_select ".cleaner-month-event", text: /100 Main Street/
    end
  end

  test "opens the month of the next confirmed job and counts only direct pending requests" do
    schedule("Later Cleaning", @now + 2.months, address: "Rua Março, 300").accept!
    next_job = schedule("Next Cleaning", @now + 1.month, address: "Rua Fevereiro, 200").accept!
    direct_request = schedule("Direct Request", @now + 2.weeks)
    job_board_booking = schedule("Job Board Booking", @now + 2.days)
    JobPost.create!(booking: job_board_booking, property: job_board_booking.property,
                    starts_at: job_board_booking.starts_at, ends_at: job_board_booking.ends_at, suggested_price: 150)

    travel_to(@now) do
      sign_in @cleaner
      get cleaner_bookings_path

      assert_response :success
      assert_select ".sabai-metric", text: /Pending requests\s*1/
      assert_select "#weekly-agenda .cleaner-empty", text: "No cleanings or pending requests this week."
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
      assert_select ".cleaner-month-event", text: /Rua Fevereiro, 200/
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
      assert_select "#history .sabai-booking-row", count: 3
      assert_select ".sabai-metric", text: /This week’s earnings\s*\$300\.00/
      assert_select "#history a[href=?]", cleaner_booking_path(manual), text: /Cleaning Done/
      assert_select "#history a[href=?]", cleaner_booking_path(automatic), text: /Cleaning Done/
    end
  end

  test "enforces precise_location? privacy, hides complements and access instructions, and isolates cleaners" do
    authorized = schedule(
      "Flat 1", @now,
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
    ).accept!
    pending = schedule("Pending Flat", @now + 1.day,
                       address: "Rua Privada Pendente, 9017, ap 12",
                       neighborhood: "Botafogo",
                       access_instructions: "Pending lockbox")
    declined = schedule("Declined Flat", @now + 2.days,
                        address: "Rua Privada Recusada, 7029, ap 34",
                        neighborhood: "Flamengo",
                        access_instructions: "Declined lockbox").decline!
    cancelled = schedule("Cancelled Flat", @now + 3.days,
                         address: "Rua Privada Cancelada, 8037, ap 56",
                         neighborhood: "Laranjeiras",
                         access_instructions: "Cancelled lockbox")
    cancelled.cancel!
    other_cleaner = create_user(:cleaner, "dashboard-other@example.test")
    other_booking = schedule("Private Assignment", @now, cleaner: other_cleaner,
                             address: "Rua Outro Cleaner, 5041",
                             neighborhood: "Leblon",
                             access_instructions: "Other cleaner lockbox").accept!

    travel_to(@now) do
      sign_in @cleaner
      get cleaner_bookings_path

      assert_response :success
      assert_select "#today #featured-job-heading", text: "Rua Visconde de Pirajá, 450"
      assert_select "#today a[href=?]", cleaner_booking_path(authorized)
      assert_select "#weekly-agenda a[href=?]", cleaner_booking_path(authorized),
                    text: /Rua Visconde de Pirajá, 450.*Ipanema/m
      assert_select ".cleaner-calendar-job.cleaner-calendar-accepted[href=?]",
                    cleaner_schedule_path(date: @now.to_date, anchor: "booking_#{authorized.id}"),
                    text: "Rua Visconde de Pirajá, 450"
      assert_select "#weekly-agenda a[href=?]", cleaner_booking_path(pending), text: /Botafogo/
      assert_select "#history a[href=?]", cleaner_booking_path(declined), text: /Flamengo/
      assert_select "#history a[href=?]", cleaner_booking_path(cancelled), text: /Laranjeiras/
      assert_select "a[href=?]", cleaner_booking_path(other_booking), count: 0

      [
        "Apto 802", "Secret keypad 9999",
        "Rua Privada Pendente", "9017", "ap 12", "Pending lockbox",
        "Rua Privada Recusada", "7029", "ap 34", "Declined lockbox",
        "Rua Privada Cancelada", "8037", "ap 56", "Cancelled lockbox",
        "Rua Outro Cleaner", "5041", "Other cleaner lockbox", other_booking.property.name
      ].each do |sensitive_fragment|
        assert_not_includes response.body, sensitive_fragment
      end

      get cleaner_booking_path(authorized)
      assert_response :success
      assert_includes response.body, "Apto 802"
      assert_includes response.body, "Secret keypad 9999"

      sign_out @cleaner
      sign_in other_cleaner
      get cleaner_bookings_path
      assert_response :success
      assert_select "#today #featured-job-heading", text: "Rua Outro Cleaner, 5041"
      assert_not_includes response.body, "Rua Visconde de Pirajá"
    end
  end

  test "formats legacy addresses safely on the cleaner dashboard without showing custom names as destination" do
    legacy_br = schedule("Copacabana Studio", @now.change(hour: 12),
                         address: "Rua Exemplo, 100, ap 301", neighborhood: "Copacabana").accept!
    legacy_simple = schedule("Downtown Flat", @now + 1.day,
                             address: "100 Main Street", neighborhood: "Downtown").accept!

    travel_to(@now) do
      sign_in @cleaner
      get cleaner_bookings_path

      assert_response :success
      assert_select "#today #featured-job-heading", text: "Rua Exemplo, 100"
      assert_select "#weekly-agenda a[href=?]", cleaner_booking_path(legacy_br),
                    text: /Rua Exemplo, 100.*Copacabana/m
      assert_select "#weekly-agenda a[href=?]", cleaner_booking_path(legacy_simple),
                    text: /100 Main Street.*Downtown/m
      assert_select ".cleaner-calendar-job", text: "Rua Exemplo, 100"
      assert_select ".cleaner-calendar-job", text: "100 Main Street"
      assert_not_includes response.body, "ap 301"
      assert_not_includes response.body, "Copacabana Studio"
      assert_not_includes response.body, "Downtown Flat"
    end
  end

  test "falls back to neighborhood for ambiguous comma-less legacy addresses while keeping details accessible" do
    ambiguous = schedule("Ambiguous Flat", @now.change(hour: 12),
                         address: "Rua das Flores 120 apto 301", neighborhood: "Laranjeiras").accept!

    travel_to(@now) do
      sign_in @cleaner
      get cleaner_bookings_path

      assert_response :success
      assert_select "#today #featured-job-heading", text: "Laranjeiras"
      assert_select ".cleaner-calendar-job", text: "Laranjeiras"
      assert_not_includes response.body, "apto 301"
      assert_not_includes response.body, "Rua das Flores"

      get cleaner_booking_path(ambiguous)
      assert_response :success
      assert_includes response.body, "Rua das Flores 120 apto 301"
    end
  end

  test "updates cleaner agenda, calendar and turbo frame across pending, accepted, cancelled and declined transitions" do
    booking = schedule("Lifecycle Flat", @now + 1.day,
                       address: "Rua Transição, 4129, ap 701",
                       neighborhood: "Botafogo",
                       access_instructions: "Lifecycle code 4321")
    declined_booking = schedule("Decline Flat", @now + 2.days,
                                address: "Rua Recusa, 6183, ap 205",
                                neighborhood: "Flamengo",
                                access_instructions: "Decline code 8765")
    day = booking.starts_at.to_date

    travel_to(@now) do
      sign_in @cleaner

      get cleaner_bookings_path
      assert_response :success
      assert_select ".sabai-metric", text: /Pending requests\s*2/
      assert_select "#weekly-agenda a[href=?]", cleaner_booking_path(booking), text: /Botafogo.*Pending request/m
      assert_select ".cleaner-calendar-job", count: 0
      assert_no_sensitive_text(response.body, "Rua Transição", "4129", "ap 701", "Lifecycle code 4321",
                               "Rua Recusa", "6183", "ap 205", "Decline code 8765")

      patch accept_cleaner_booking_path(booking)
      assert_redirected_to cleaner_booking_path(booking)

      get cleaner_bookings_path
      assert_response :success
      assert_select ".sabai-metric", text: /Pending requests\s*1/
      assert_select "#weekly-agenda a[href=?]", cleaner_booking_path(booking), text: /Rua Transição, 4129.*Botafogo/m
      assert_select ".cleaner-calendar-job.cleaner-calendar-accepted[href=?]",
                    cleaner_schedule_path(date: day, anchor: "booking_#{booking.id}"),
                    text: "Rua Transição, 4129"
      assert_no_sensitive_text(response.body, "ap 701", "Lifecycle code 4321", "Rua Recusa", "6183", "ap 205")

      get cleaner_bookings_path(calendar_date: day), headers: { "Turbo-Frame" => "cleaner-overview-calendar" }
      assert_response :success
      assert_select "turbo-frame#cleaner-overview-calendar .cleaner-calendar-job.cleaner-calendar-accepted",
                    text: "Rua Transição, 4129"

      patch decline_cleaner_booking_path(declined_booking)
      assert_redirected_to cleaner_requests_path

      patch cancel_cleaner_booking_path(booking)
      assert_redirected_to cleaner_booking_path(booking)

      get cleaner_bookings_path
      assert_response :success
      assert_select ".sabai-metric", text: /Pending requests\s*0/
      assert_select "#weekly-agenda a[href=?]", cleaner_booking_path(booking), count: 0
      assert_select "#weekly-agenda a[href=?]", cleaner_booking_path(declined_booking), count: 0
      assert_select ".cleaner-calendar-job", count: 0
      assert_select "#history a.cleaner-booking-cancelled[href=?]", cleaner_booking_path(booking), text: /Botafogo/
      assert_select "#history a[href=?]", cleaner_booking_path(declined_booking), text: /Flamengo/
      assert_no_sensitive_text(response.body, "Rua Transição", "4129", "ap 701", "Lifecycle code 4321",
                               "Rua Recusa", "6183", "ap 205", "Decline code 8765")

      get cleaner_bookings_path(calendar_date: day), headers: { "Turbo-Frame" => "cleaner-overview-calendar" }
      assert_response :success
      assert_select "turbo-frame#cleaner-overview-calendar .cleaner-calendar-job", count: 0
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

  def assert_no_sensitive_text(html, *fragments)
    fragments.each do |fragment|
      assert_not_includes html, fragment
    end
  end

  def schedule(name, starts_at, cleaner: @cleaner, **property_attributes)
    create_availability(cleaner, starts_at.wday) unless cleaner.availabilities.exists?(wday: starts_at.wday)
    property = create_property(@host, name: name, access_instructions: "Test lockbox instructions",
                               **property_attributes)
    request_booking(host: @host, cleaner: cleaner, property: property,
                    starts_at: starts_at, ends_at: starts_at + 1.hour)
  end

  def finish(booking)
    booking.start!
    booking.tasks.each(&:complete!)
    booking.complete!
  end

  def create_completed_jobs
    previous = schedule("Old Studio", @now - 3.days, address: "Rua Antiga, 15", neighborhood: "Glória").accept!
    current = schedule("Harbor Loft", @now.change(hour: 8),
                       address: "Rua Porto, 70, ap 302", neighborhood: "Flamengo").accept!
    undated = schedule("Legacy Studio", @now - 4.days, address: "Rua Legado, 25", neighborhood: "Catete").accept!
    travel_to(undated.starts_at) { finish(undated) }
    undated.update_column(:completed_at, nil)
    travel_to(previous.starts_at) { finish(previous) }
    travel_to(current.starts_at) { finish(current) }
  end

  def assert_schedule_summary
    assert_select ".cleaner-calendar a[aria-current='date'] time[datetime='2030-01-07']"
    assert_select ".cleaner-calendar-job.cleaner-calendar-in_progress", text: "Rua Rio, 10"
    assert_select ".cleaner-calendar-job.cleaner-calendar-completed", text: "Rua Porto, 70"
    assert_select ".cleaner-calendar-job.cleaner-calendar-accepted", text: "Rua Parque, 30"
    assert_select ".cleaner-calendar-job", text: /Garden Flat|Rua Jardim|Botafogo/, count: 0
    assert_select ".cleaner-availability", text: /Mon.*8:00 AM.*6:00 PM/m
    assert_select "a[href='#{edit_cleaner_availability_path}']", text: "Manage availability"
  end
end
