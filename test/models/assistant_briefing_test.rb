require "test_helper"
require_relative "../support/booking_test_helpers"

class AssistantBriefingTest < ActiveSupport::TestCase
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "briefing-host@example.test")
    @other_host = create_user(:host, "briefing-other-host@example.test")
    @cleaner = create_user(:cleaner, "briefing-cleaner@example.test")
    @other_cleaner = create_user(:cleaner, "briefing-other-cleaner@example.test")
    [@cleaner, @other_cleaner].each { |cleaner| 7.times { |wday| create_availability(cleaner, wday) } }
    @loft = create_property(@host, name: "Sunset Loft")
    @studio = create_property(@host, name: "Garden Studio")
    @foreign = create_property(@other_host, name: "Foreign Villa")
    @now = ScheduleClock.now
    @day = @now.tomorrow.beginning_of_day
  end

  test "Host prioritizes turnover and cancellation alerts ahead of requests and confirmed work" do
    turnover(@loft, next_check_in: 12)
    turnover(@studio)
    turnover(@foreign, next_check_in: 12)
    booking(@loft, 13..15, :cancelled)
    booking(@studio, 14..16, :pending)
    booking(@loft, 16..18, :accepted)
    booking(@foreign, 10..12, :accepted, cleaner: @other_cleaner)

    briefing = AssistantBriefing.new(@host, now: @now)
    alerts = briefing.alerts

    assert_equal %i[turnover_conflicts awaiting_confirmation upcoming], alerts.map(&:kind)
    assert_equal %i[urgent pending info], alerts.map(&:severity)
    assert_equal 2, briefing.actionable_alerts.size
    assert_includes alerts.first.path, "/host/calendar?date=#{@day.to_date}"
    assert_equal @studio, alerts[1].requests.first.property
    assert_no_match(/Foreign Villa/, alerts.inspect)
  end

  test "Cleaner sees owned schedule problems, pending requests, cancellations and upcoming work" do
    booking(@loft, 10..12, :accepted)
    booking(@studio, 11..13, :accepted)
    booking(@studio, 12..14, :pending)
    booking(@studio, 16..19, :accepted)
    booking(@foreign, 14..16, :cancelled)
    booking(@foreign, 10..12, :accepted, cleaner: @other_cleaner)

    alerts = AssistantBriefing.new(@cleaner, now: @now).alerts

    expected = %i[confirmed_conflicts outside_hours potential_conflicts cancelled upcoming upcoming upcoming]
    assert_equal expected, alerts.map(&:kind)
    assert_includes alerts.first.detail, "Confirmed overlap"
    assert_includes alerts[2].detail, "Potential overlap"
    assert_equal 1, alerts[2].requests.size
    details = alerts.map(&:detail).join(" ")
    assert_includes details, @loft.neighborhood
    assert_no_match(/Sunset Loft|Garden Studio|Foreign Villa|100 Main Street/, details)
    assert_no_match(/Foreign Villa/, alerts.reject { |alert| alert.kind == :cancelled }.inspect)
  end

  test "ignores resolved requests and old cancellations on the next briefing" do
    pending = booking(@loft, 10..12, :pending)
    expired = booking(@studio, 10..12, :pending)
    expired.update_columns(starts_at: @now - 2.hours, ends_at: @now - 1.hour)
    old = booking(@studio, 12..14, :cancelled)
    old.update_columns(starts_at: @now - 3.days, ends_at: @now - 3.days + 2.hours)
    assert_equal [:pending], AssistantBriefing.new(@cleaner, now: @now).alerts.map(&:kind)

    pending.decline!(notify: false)
    assert_empty AssistantBriefing.new(@cleaner, now: @now).alerts
    assert_empty AssistantBriefing.new(@host, now: @now).alerts
    assert_empty AssistantBriefing.new(User.new(role: :admin), now: @now).alerts
  end

  test "a turnover keeps its issue until confirmed and returns to cleaning needed after cancellation" do
    turnover(@studio)
    initial = issues.first
    assert_equal :cleaning_needed, initial.kind
    assert_includes initial.path, "start_time=11%3A00"
    assert_includes initial.path, "end_time=13%3A00"

    request = booking(@studio, 11..13, :pending)
    assert_equal([[:awaiting_confirmation, initial.key]], issues.map { |alert| [alert.kind, alert.key] })
    request.decline!(notify: false)
    assert_equal [:cleaning_needed], issues.map(&:kind)

    confirmed = booking(@studio, 11..13, :pending)
    confirmed.accept!(notify: false)
    assert_empty issues
    confirmed.cancel!
    assert_equal([[:cleaning_needed, initial.key]], issues.map { |alert| [alert.kind, alert.key] })
  end

  test "an outstanding turnover survives its checkout and its past date is not prefilled" do
    turnover(@studio)
    alert = AssistantBriefing.new(@host, now: @day + 9.days).actionable_alerts.first
    assert_equal :cleaning_needed, alert.kind
    assert_equal "/host/properties/#{@studio.id}/bookings/new", alert.path
  end

  test "a future cancellation stays actionable until the slot has a replacement" do
    cancelled = booking(@studio, 10..12, :cancelled)
    cancelled.update_column(:updated_at, ScheduleClock.instant(@now) - 8.days)
    assert_equal [:cancelled], issues.map(&:kind)

    booking(@studio, 10..12, :accepted)
    briefing = AssistantBriefing.new(@host, now: @now)
    assert_empty briefing.actionable_alerts
    assert_equal [:upcoming], briefing.alerts.map(&:kind)
  end

  test "working-hours alert clears when availability covers the booking" do
    confirmed = booking(@studio, 7..9, :accepted)
    briefing = AssistantBriefing.new(@cleaner, now: @now)
    assert_equal [:outside_hours], briefing.actionable_alerts.map(&:kind)
    assert_equal :urgent, briefing.actionable_alerts.first.severity

    @cleaner.availabilities.find_by!(wday: confirmed.starts_at.wday).update!(starts_at: Time.zone.parse("07:00"))
    refreshed = AssistantBriefing.new(@cleaner, now: @now)
    assert_empty refreshed.actionable_alerts
    assert_equal [:upcoming], refreshed.alerts.map(&:kind)
  end

  private

  def issues
    AssistantBriefing.new(@host, now: @now).actionable_alerts
  end

  def booking(property, hours, status, cleaner: @cleaner)
    staging = @day + 9.days + 10.hours
    record = request_booking(host: property.user, cleaner: cleaner, property: property,
                             starts_at: staging, ends_at: staging + 2.hours)
    record.update_columns(status: status, starts_at: @day + hours.begin.hours, ends_at: @day + hours.end.hours,
                          updated_at: ScheduleClock.instant(@now) - 1.hour)
    record
  end

  def turnover(property, next_check_in: nil)
    property.reservations.create!(check_in_at: @day - 1.day + 15.hours, check_out_at: @day + 11.hours)
    return unless next_check_in

    property.reservations.create!(check_in_at: @day + next_check_in.hours, check_out_at: @day + 8.days + 11.hours)
  end
end
