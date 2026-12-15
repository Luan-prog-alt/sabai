require "test_helper"
require_relative "../support/booking_test_helpers"

class AssistantDeskTest < ActiveSupport::TestCase
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "desk-host@example.test")
    @other_host = create_user(:host, "desk-other-host@example.test")
    @cleaner = create_user(:cleaner, "desk-cleaner@example.test", name: "Carla Cleaner")
    @other_cleaner = create_user(:cleaner, "desk-other-cleaner@example.test")
    [@cleaner, @other_cleaner].each { |cleaner| 7.times { |wday| create_availability(cleaner, wday) } }
    @loft = create_property(@host, name: "Sunset Loft", address: "12 Secret Street",
                                   access_instructions: "Gate code 4521", notes: "Mind the cat")
    @studio = create_property(@host, name: "Copacabana Studio")
    @foreign = create_property(@other_host, name: "Other Host Villa")
    @day = ScheduleClock.now.beginning_of_day + 3.days
    @mine = book(@host, @cleaner, @loft, 10)
    @foreign_booking = book(@other_host, @other_cleaner, @foreign, 10)
  end

  test "a host sees only the cleanings of their own properties, and a cleaner only their own" do
    host_card = card(@host, "cleanings")
    cleaner_card = card(@cleaner, "cleanings")

    assert_equal [@mine], host_card.bookings
    assert_equal [@mine], cleaner_card.bookings
    assert_equal ["1 cleaning coming up."], host_card.lines
    assert_empty card(@other_cleaner, "cleanings").bookings - [@foreign_booking]
    assert_equal ["No cleanings today."], card(@host, "cleanings", timeframe: "today").lines
  end

  test "the summary counts and adds up only the person's own cleanings" do
    @mine.accept!
    travel_to(@mine.starts_at) { @mine.start! }
    @mine.tasks.each { |task| task.update!(done: true) }
    travel_to(@mine.starts_at + 1.hour) { @mine.complete! }
    book(@host, @cleaner, @studio, 14)

    lines = card(@host, "summary", timeframe: "all").lines

    assert_includes lines, "2 cleanings: 1 pending and 1 completed."
    assert_includes lines, "Spent on completed cleanings: #{ActionController::Base.helpers.number_to_currency(@mine.price)}."
    assert_includes card(@cleaner, "summary", timeframe: "all").lines.join, "Earned on completed cleanings"
    assert_includes card(@other_host, "summary", timeframe: "all").lines, "1 cleaning: 1 pending."
  end

  test "asking for a cleaning only builds links to the person's own properties, with the time filled in" do
    route = { date: @day.to_date, start_time: "10:00", property: "sunset loft" }
    found = card(@host, "request_cleaning", **route)

    assert_equal [["Choose a cleaner for Sunset Loft",
                   "/host/properties/#{@loft.id}/bookings/new?cleaning_date=#{@day.to_date.iso8601}" \
                   "&end_time=12%3A00&start_time=10%3A00"]], found.links
    assert_match(/Nothing is requested yet/, found.lines.first)

    someone_elses = card(@host, "request_cleaning", property: "Other Host Villa")
    own_pages = [@studio.id, @loft.id].map { |id| "/host/properties/#{id}/bookings/new" }
    assert_equal own_pages, someone_elses.links.map(&:last)
    assert_equal [["Add a property", "/host/properties/new"]],
                 card(create_user(:host, "desk-empty@example.test"), "request_cleaning").links
  end

  test "a period that cannot be booked is not filled in" do
    [{ date: @day.to_date }, { start_time: "10:00" }, { date: @day.to_date, start_time: "23:30" },
     { date: @day.to_date, start_time: "10:00", end_time: "09:00" }].each do |fields|
      links = card(@host, "request_cleaning", property: "Sunset Loft", **fields).links

      assert_equal ["/host/properties/#{@loft.id}/bookings/new"], links.map(&:last), fields.inspect
    end
  end

  test "cancelling, reviewing and answering requests only point to the person's own cleanings" do
    assert_equal [@mine], card(@host, "cancel_cleaning").bookings
    assert_equal [@mine], card(@cleaner, "pending_requests").bookings
    host_requests = card(@host, "pending_requests")
    assert_equal [@mine], host_requests.bookings
    assert_equal [["See all your cleanings", "/host/bookings"]], host_requests.links
    assert_empty card(@host, "review_cleaning").bookings
    assert_equal "/host/bookings/#{@mine.id}", AssistantDesk.new(@host).booking_path(@mine)
    assert_equal "/cleaner/bookings/#{@mine.id}", AssistantDesk.new(@cleaner).booking_path(@mine)
  end

  test "host pending requests respect the requested timeframe and include only pending statuses" do
    now = @day + 8.hours
    tomorrow = request_booking(host: @host, cleaner: @other_cleaner, property: @studio,
                               starts_at: @day.tomorrow + 10.hours, ends_at: @day.tomorrow + 12.hours)
    outside_timeframe = request_booking(host: @host, cleaner: @other_cleaner, property: @studio,
                                        starts_at: @day + 14.hours, ends_at: @day + 16.hours)
    %w[accepted declined in_progress completed cancelled].each_with_index do |status, index|
      booking = request_booking(host: @host, cleaner: @other_cleaner, property: @studio,
                                starts_at: @day + (index + 1).days + 10.hours,
                                ends_at: @day + (index + 1).days + 12.hours)
      booking.update_column(:status, status)
    end

    today = card(@host, "pending_requests", timeframe: "today", now: now)
    assert_equal [@mine, outside_timeframe], today.bookings
    assert_equal "2 cleaning requests are waiting for cleaners' responses.", today.lines.first
    assert_equal [@mine, outside_timeframe, tomorrow], card(@host, "pending_requests", timeframe: "all", now: now).bookings
  end

  test "cleaner pending requests keep their upcoming-only copy, timeframe and link" do
    tomorrow = request_booking(host: @host, cleaner: @cleaner, property: @studio,
                               starts_at: @day.tomorrow + 10.hours, ends_at: @day.tomorrow + 12.hours)
    now = @day + 8.hours
    found = card(@cleaner, "pending_requests", timeframe: "today", now: now)

    assert_equal [@mine, tomorrow], found.bookings
    assert_equal "Requests waiting for you", found.title
    assert_equal [["See all requests", "/cleaner/requests"]], found.links
  end

  test "a cleaner is only offered to cancel what they already accepted, like the button on the page" do
    assert_empty card(@cleaner, "cancel_cleaning").bookings
    assert_includes card(@cleaner, "cancel_cleaning").lines, "No cleaning can be cancelled right now."

    @mine.accept!
    assert_equal [@mine], card(@cleaner, "cancel_cleaning").bookings
  end

  test "a cleaning that already started still counts as coming up until it ends" do
    @mine.accept!
    during = AssistantDesk.new(@host, now: @mine.starts_at + 30.minutes)
    after = AssistantDesk.new(@host, now: @mine.ends_at + 1.minute)
    route = AssistantRouter::Route.new(intent: "cleanings", timeframe: "upcoming", date: nil, start_time: nil,
                                       end_time: nil, selection: nil, property: nil)

    assert_equal [@mine], during.card(route).bookings
    assert_empty after.card(route).bookings
    assert_includes card(@host, "summary").lines, "1 cleaning coming up."
  end

  test "a property name in another alphabet only matches itself" do
    sea = create_property(@host, name: "海の家")
    create_property(@host, name: "山の家")

    links = card(@host, "request_cleaning", property: "海の家").links
    assert_equal ["/host/properties/#{sea.id}/bookings/new"], links.map(&:last)
    assert_equal 4, card(@host, "request_cleaning", property: "???").links.size
    assert_equal 1, card(@host, "request_cleaning", property: "SUNSET LÓFT").links.size
  end

  test "an intent of another profile, or one answered by the help page, gives no card" do
    assert_nil card(@cleaner, "request_cleaning")
    assert_nil card(@host, "find_jobs")
    assert_nil card(@host, "help")
    assert_nil card(create_user(:admin, "desk-admin@example.test"), "cleanings")
  end

  test "no card carries an address, access instructions or notes" do
    intents = AssistantRouter::INTENTS["host"] - AssistantRouter::ANSWERED_ELSEWHERE
    text = intents.map { |intent| card(@host, intent, timeframe: "all").then { |c| [c.title, c.lines, c.links] } }.to_s

    assert_no_match(/Secret Street|4521|Mind the cat|Other Host Villa/, text)
  end

  private

  def book(host, cleaner, property, hour)
    request_booking(host: host, cleaner: cleaner, property: property, starts_at: @day + hour.hours,
                    ends_at: @day + (hour + 2).hours)
  end

  def card(user, intent, now: ScheduleClock.now, **fields)
    blank = { timeframe: "upcoming", date: nil, start_time: nil, end_time: nil, selection: nil, property: nil }
    AssistantDesk.new(user, now: now).card(AssistantRouter::Route.new(intent: intent, **blank, **fields))
  end
end
