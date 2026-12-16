require "test_helper"
require_relative "../support/booking_test_helpers"
require_relative "../support/embedding_test_helpers"

class CleanerScheduleGapsTest < ActiveSupport::TestCase
  include BookingTestHelpers
  include EmbeddingTestHelpers

  setup do
    travel_to Time.utc(2027, 2, 1, 10)
    @now = ScheduleClock.now
    @day = @now.beginning_of_day
    @host = create_user(:host, "gaps-host@example.test")
    @cleaner = create_user(:cleaner, "gaps-cleaner@example.test")
    @property = create_property(@host)
    create_availability(@cleaner, @day.wday)
    create_availability(@cleaner, @day.tomorrow.wday)
  end

  test "merges overlapping and adjacent confirmed bookings and clips them to working hours" do
    booking(6..11, :in_progress)
    booking(10..12, :accepted)
    booking(12..13, :accepted)
    booking(16..20, :accepted)
    booking(20..21, :accepted)

    assert_equal [[13, 16]], hours(desk.cleaner_schedule_gaps(timeframe: "today"))
  end

  test "flags overlapping pending requests without blocking time or exposing other accounts" do
    other = create_user(:cleaner, "gaps-other@example.test")
    create_availability(other, @day.wday)
    booking(14..15, :accepted, cleaner: other)
    booking(8..11, :pending)
    booking(10..11, :pending)
    booking(11..13, :completed)
    booking(13..14, :cancelled)
    booking(14..15, :declined)
    booking(12..13, :accepted)
    booking(13..14, :pending, cleaner: other)
    pending = booking(11..12, :pending)
    pending_across = booking(11..14, :pending)

    gaps = desk.cleaner_schedule_gaps(date: @day.to_date)
    assert_equal @day + 10.hours, gaps.first.starts_at
    assert_equal [[10, 12], [13, 18]], hours(gaps)
    assert_equal [[pending.id, pending_across.id], [pending_across.id]], gaps.map(&:pending_request_ids)
    assert_empty AssistantDesk.new(@host, now: @now).cleaner_schedule_gaps
  end

  test "reads full unbooked working hours, skips unconfigured days and excludes elapsed availability" do
    assert_equal [[8, 18]], hours(desk.cleaner_schedule_gaps(timeframe: "tomorrow"))
    assert_empty desk.cleaner_schedule_gaps(date: @day.to_date + 2)
    assert_empty desk.cleaner_schedule_gaps(date: @day.to_date - 1)
    assert_empty AssistantDesk.new(@cleaner, now: @day + 18.hours).cleaner_schedule_gaps(timeframe: "today")
    booking(6..20, :accepted)
    assert_empty desk.cleaner_schedule_gaps(timeframe: "today")
  end

  test "supports upcoming calendar timeframes and stops at the scheduling horizon" do
    periods = { "this_week" => @day.all_week, "next_week" => @day.next_week.all_week,
                "this_month" => @day.all_month, "next_month" => @day.next_month.all_month }
    periods.each do |timeframe, range|
      slots = desk.cleaner_schedule_gaps(timeframe: timeframe)
      assert_predicate slots, :present?
      assert(slots.all? { |gap| range.cover?(gap.starts_at) && range.cover?(gap.ends_at) })
    end

    horizon = ScheduleClock.latest
    create_availability(@cleaner, horizon.wday) unless @cleaner.availabilities.exists?(wday: horizon.wday)
    slots = desk.cleaner_schedule_gaps
    assert_equal @now, slots.first.starts_at
    assert_equal horizon, slots.last.ends_at
    assert_empty desk.cleaner_schedule_gaps(timeframe: "past")
    assert_empty desk.cleaner_schedule_gaps(date: ScheduleClock.latest.to_date + 1)
  end

  test "includes a booking that starts before the requested day and extends into its working hours" do
    booking(22..33, :accepted)

    assert_equal [[9, 18]], hours(desk.cleaner_schedule_gaps(timeframe: "tomorrow"))
  end

  test "starts actionable availability at the configured local wall clock" do
    settings = Rails.configuration.x
    original_zone = settings.schedule_time_zone
    settings.schedule_time_zone = "Brasilia"
    travel_to Time.utc(2027, 2, 1, 13, 30)

    gaps = AssistantDesk.new(@cleaner).cleaner_schedule_gaps(timeframe: "today")
    assert_equal [@day + 10.hours + 30.minutes, @day + 18.hours], [gaps.first.starts_at, gaps.first.ends_at]
  ensure
    settings.schedule_time_zone = original_zone
  end

  test "answers specific dates and upcoming periods in both languages without OpenAI" do
    stub_openai
    booking(11..12, :pending)
    english = AssistantQuestion.new(@cleaner, "When am I free on #{@day.to_date.iso8601}?")
    assert_equal "schedule_gaps", english.result.intent
    portuguese = AssistantQuestion.new(@cleaner, "Quais horários livres amanhã?")
    follow_up = AssistantQuestion.new(@cleaner, "And tomorrow?", context: english.context_selection)

    assert_equal ["Feb 1, 2027, 10:00–18:00 (a pending request overlaps this time)"], english.result.card.lines
    assert_equal ["02/02/2027, 08:00–18:00"], portuguese.result.card.lines
    assert_equal ["Feb 2, 2027, 08:00–18:00"], follow_up.result.card.lines
    assert_empty @openai_seen.values.flatten
  end

  test "distinguishes a Portuguese dated gap question from an availability configuration request" do
    stub_router { [200, route_body("availability")] }
    travel_to Time.utc(2026, 12, 18, 10)
    create_availability(@cleaner, Date.new(2026, 12, 19).wday)

    gaps = AssistantQuestion.new(@cleaner, "Tenho horários disponíveis em 2026-12-19?").result
    assert_equal "schedule_gaps", gaps.intent
    assert_equal ["19/12/2026, 08:00–18:00"], gaps.card.lines
    assert_empty @openai_seen.values.flatten

    configuration = AssistantQuestion.new(@cleaner, "Quero alterar meus horários disponíveis.").result
    assert_equal "availability", configuration.intent
    assert_equal "Sua disponibilidade", configuration.card.title
  end

  private

  def desk
    AssistantDesk.new(@cleaner, now: @now)
  end

  def hours(gaps)
    gaps.map { |gap| [gap.starts_at.hour, gap.ends_at.hour] }
  end

  def booking(window, status, cleaner: @cleaner)
    staging = @day.next_week + 10.hours
    record = request_booking(host: @host, cleaner: cleaner, property: @property,
                             starts_at: staging, ends_at: staging + 1.hour)
    record.update_columns(status: status, starts_at: @day + window.begin.hours, ends_at: @day + window.end.hours)
    record
  end
end
