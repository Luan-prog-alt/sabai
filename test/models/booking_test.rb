require "test_helper"
require_relative "../support/booking_test_helpers"

class BookingTest < ActiveSupport::TestCase
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "host@example.test")
    @cleaner = create_user(:cleaner, "cleaner@example.test", price_per_cleaning: 125)
    @property = create_property(@host)
    @starts_at = Time.zone.local(2030, 1, 7, 10)
    @ends_at = @starts_at + 2.hours
    create_availability(@cleaner, @starts_at.wday)
  end

  test "request snapshots cleaner price and creates default tasks" do
    booking = request_booking

    assert booking.pending?
    assert_equal 125, booking.price
    assert_equal 4, booking.tasks.count
  end

  test "only valid transitions can complete the booking" do
    booking = request_booking

    assert_raises(Booking::InvalidTransition) { booking.start! }

    booking.accept!
    assert booking.accepted?
    assert_raises(Booking::InvalidTransition) { booking.complete! }

    start_on_scheduled_day(booking)
    assert booking.in_progress?
    booking.tasks.each(&:complete!)
    booking.complete!

    assert booking.completed?
    assert booking.started_at
    assert booking.completed_at
  end

  test "a cleaning cannot be requested for a day that has already passed, but still can for today" do
    travel_to(@starts_at + 7.days + 5.hours) do
      error = assert_raises(ActiveRecord::RecordInvalid) { request_booking }
      assert_includes error.record.errors[:starts_at], "can't be on a day that has already passed"

      earlier_today = request_booking(starts_at: @starts_at + 7.days, ends_at: @ends_at + 7.days)
      assert earlier_today.pending?
    end
  end

  test "a cleaning can only be started from its scheduled day on" do
    booking = request_booking.accept!

    error = assert_raises(Booking::InvalidTransition) { booking.start! }
    assert_match "scheduled for January 07, 2030 and cannot be started before that day", error.message

    travel_to(@starts_at.beginning_of_day - 1.second) do
      assert_raises(Booking::InvalidTransition) { booking.start! }
    end
    assert booking.reload.accepted?
    assert_nil booking.started_at

    travel_to(@starts_at.beginning_of_day) { booking.start! }
    assert booking.in_progress?
  end

  test "a late cleaning can still be started after its scheduled day" do
    booking = request_booking.accept!

    travel_to(@starts_at + 2.days) { booking.start! }

    assert booking.in_progress?
  end

  test "decline and cancellation are limited to their allowed states" do
    declined_booking = request_booking
    declined_booking.decline!
    assert declined_booking.declined?
    assert_raises(Booking::InvalidTransition) { declined_booking.cancel! }

    cancelled_booking = request_booking(starts_at: @starts_at + 3.hours, ends_at: @ends_at + 3.hours)
    cancelled_booking.accept!
    cancelled_booking.cancel!
    assert cancelled_booking.cancelled?
    assert_raises(Booking::InvalidTransition) { cancelled_booking.start! }
  end

  test "a pending request does not reserve the cleaner: only the accepted one blocks the time" do
    first = request_booking
    second = request_for(@cleaner, create_property(@host, name: "Second property"))
    assert second.pending?

    first.accept!

    error = assert_raises(ActiveRecord::RecordInvalid) do
      request_for(@cleaner, create_property(@host, name: "Third property"))
    end
    assert_includes error.record.errors.full_messages.join, "not available"
    error = assert_raises(Booking::InvalidTransition) { second.accept! }
    assert_equal "The cleaner is no longer available for this time", error.message
    assert second.reload.pending?
  end

  test "a pending request does not reserve the property: only the accepted one blocks the time" do
    another_cleaner = create_user(:cleaner, "another@example.test")
    third_cleaner = create_user(:cleaner, "third@example.test")
    [another_cleaner, third_cleaner].each { |cleaner| create_availability(cleaner, @starts_at.wday) }
    first = request_booking
    second = request_for(another_cleaner, @property)
    assert second.pending?

    first.accept!

    error = assert_raises(ActiveRecord::RecordInvalid) { request_for(third_cleaner, @property) }
    assert_includes error.record.errors.full_messages.join, "already has a confirmed cleaning"
    assert_raises(ActiveRecord::RecordInvalid) { second.accept! }
    assert second.reload.pending?
  end

  test "a declined or cancelled booking frees the time again" do
    request_booking.accept!.cancel!
    assert request_for(@cleaner, create_property(@host, name: "Second property")).accept!.accepted?
  end

  test "rejects an invalid time range" do
    booking = Booking.new(
      property: @property,
      cleaner: @cleaner,
      starts_at: @ends_at,
      ends_at: @starts_at
    )

    assert_not booking.valid?
    assert_includes booking.errors[:ends_at], "must be after the start time"
  end

  private

  def request_booking(starts_at: @starts_at, ends_at: @ends_at)
    super(host: @host, cleaner: @cleaner, property: @property, starts_at: starts_at, ends_at: ends_at)
  end

  def request_for(cleaner, property)
    Booking.request!(host: @host, cleaner: cleaner, property: property,
                     attributes: { starts_at: @starts_at, ends_at: @ends_at })
  end
end
