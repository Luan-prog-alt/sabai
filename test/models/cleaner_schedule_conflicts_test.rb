require "test_helper"
require_relative "../support/booking_test_helpers"

class CleanerScheduleConflictsTest < ActiveSupport::TestCase
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "conflicts-host@example.test")
    @cleaner = create_user(:cleaner, "conflicts-cleaner@example.test")
    @other = create_user(:cleaner, "conflicts-other@example.test")
    [@cleaner, @other].each { |cleaner| 7.times { |wday| create_availability(cleaner, wday) } }
    @loft = create_property(@host, name: "Sunset Loft")
    @studio = create_property(@host, name: "Garden Studio")
    @now = ScheduleClock.now.beginning_of_day + 10.hours
    @day = @now.next_week.beginning_of_day
  end

  test "finds confirmed and pending overlaps once and allows adjacent appointments" do
    first = booking(@loft, 10..12, :accepted)
    second = booking(@studio, 11..13, :in_progress)
    pending = booking(@studio, 12..14, :pending)
    other_pending = booking(@loft, 13..14, :pending)
    booking(@loft, 14..15, :accepted)

    results = conflicts
    assert_equal [[first, second], [second, pending], [pending, other_pending]], results.map(&:bookings)
    assert_equal [false, true, true], results.map(&:pending?)
    assert_equal [:overlap], results.map(&:kind).uniq
    assert_match(/Confirmed overlap: Sunset Loft/, card.lines.first)
  end

  test "ignores closed bookings, expired requests and bookings assigned to another Cleaner" do
    booking(@loft, 10..12, :accepted)
    %i[cancelled declined completed].each { |status| booking(@studio, 10..12, status) }
    booking(@studio, 10..12, :accepted, cleaner: @other)
    booking(@studio, 9..12, :accepted, day: @now.beginning_of_day)
    booking(@loft, 10..11, :pending, day: @now.beginning_of_day)
    booking(@loft, 8..10, :in_progress, day: @now.beginning_of_day)
    booking(@studio, 8..10, :accepted, day: @now.beginning_of_day)

    assert_empty conflicts
    assert_empty CleanerScheduleConflicts.new(@host, now: @now).call
    assert_nil card(user: @host)
  end

  test "localizes the appointments and shows both booking links for the requested timeframe" do
    first = booking(@loft, 10..12, :accepted)
    second = booking(@studio, 11..13, :pending)
    english = card
    portuguese = card(locale: :'pt-BR')

    assert_equal "Cleaner schedule conflicts for next week", english.title
    assert_match(/Potential overlap: Sunset Loft .*10:00–12:00, confirmed/, english.lines.first)
    assert_match(/Garden Studio .*11:00–13:00, pending/, english.lines.first)
    helpers = Rails.application.routes.url_helpers
    assert_equal [helpers.cleaner_booking_path(first), helpers.cleaner_booking_path(second),
                  helpers.cleaner_schedule_path(date: @day.to_date)], english.links.map(&:last)
    assert_equal "Conflitos na agenda do Cleaner para a próxima semana", portuguese.title
    assert_includes portuguese.lines.first, "Possível sobreposição"
    assert_includes portuguese.lines.first, @day.strftime("%d/%m/%Y")
    assert_equal ["No active Cleaner schedule conflicts were found for this week."], card(timeframe: "this_week").lines
  end

  test "reports both confirmed and pending bookings outside current working hours" do
    first = booking(@loft, 16..19, :accepted)
    second = booking(@studio, 7..9, :pending)
    results = conflicts.map { |conflict| [conflict.kind, conflict.bookings] }
    assert_equal [[:availability, [second]], [:availability, [first]]], results
    assert_match(/Pending request outside your current availability/, card.lines.first)
    assert_match(/Confirmed booking outside your current availability/, card.lines.last)
  end

  test "upcoming includes a conflict still underway" do
    booking(@loft, 8..11, :in_progress, day: @now.beginning_of_day)
    booking(@studio, 9..12, :in_progress, day: @now.beginning_of_day)

    assert_match(/Confirmed overlap/, card(timeframe: "upcoming").lines.first)
  end

  private

  def booking(property, hours, status, cleaner: @cleaner, day: @day)
    # Move a valid request into legacy/conflicting data the current booking rules prevent creating.
    staging = @day + 9.days + 10.hours
    record = request_booking(host: @host, cleaner: cleaner, property: property,
                             starts_at: staging, ends_at: staging + 2.hours)
    record.update_columns(status: status, starts_at: day + hours.begin.hours, ends_at: day + hours.end.hours)
    record
  end

  def conflicts
    CleanerScheduleConflicts.new(@cleaner, now: @now).call
  end

  def card(timeframe: "next_week", locale: :en, user: @cleaner)
    route = AssistantRouter::Route.new(intent: "schedule_conflicts", timeframe: timeframe, date: nil, start_time: nil,
                                       end_time: nil, property: nil, selection: nil)
    AssistantDesk.new(user, now: @now, locale: locale).card(route)
  end
end
