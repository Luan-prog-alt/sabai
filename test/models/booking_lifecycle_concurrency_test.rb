require "test_helper"
require_relative "../support/booking_test_helpers"

class BookingLifecycleConcurrencyTest < ActiveSupport::TestCase
  include BookingTestHelpers

  # Separate PostgreSQL connections must see the committed booking.
  self.use_transactional_tests = false

  setup do
    @host = create_user(:host, "concurrency-host@example.test")
    @cleaner = create_user(:cleaner, "concurrency-cleaner@example.test", price_per_cleaning: 125)
    @property = create_property(@host)
    @starts_at = Time.zone.local(2030, 1, 7, 10)
    create_availability(@cleaner, @starts_at.wday)
    @booking = request_booking(host: @host, cleaner: @cleaner, property: @property,
                               starts_at: @starts_at, ends_at: @starts_at + 1.hour).accept!
  end

  teardown do
    @booking&.destroy!
    @property&.destroy!
    @cleaner&.destroy!
    @host&.destroy!
  end

  test "simultaneous clicks create only one start request" do
    start = ->(booking) { booking.start! }

    travel_to(@starts_at - 31.minutes) { run_concurrently(start, start) }

    assert @booking.reload.accepted?
    assert @booking.cleaning_start_requests.sole.pending?
  end

  test "approval cannot race the automatic deadline to record a late start" do
    travel_to(@starts_at - 31.minutes) { @booking.start! }
    request = @booking.cleaning_start_requests.sole

    travel_to(@booking.ends_at) do
      run_concurrently(->(booking) { booking.approve_start_request!(request.id) }, :complete_automatically!.to_proc)
    end

    assert @booking.reload.completed_automatic?
    assert_nil @booking.started_at
    assert request.reload.expired?
  end

  test "manual and repeated automatic completion cannot overwrite the result at the deadline" do
    travel_to(@starts_at) do
      @booking.start!
      @booking.tasks.each(&:complete!)
    end

    travel_to(@booking.ends_at) do
      automatic = :complete_automatically!.to_proc
      run_concurrently(:complete!.to_proc, automatic, automatic)
    end

    assert @booking.reload.completed_automatic?
    assert_equal @booking.ends_at, @booking.completed_at
    assert_equal @starts_at, @booking.started_at
    assert_equal [true], @booking.tasks.distinct.pluck(:done)
  end

  private

  def run_concurrently(*actions)
    booking_id = @booking.id
    ready = Queue.new
    start = Queue.new
    threads = actions.map do |action|
      Thread.new do
        Booking.with_connection do
          booking = Booking.find(booking_id)
          ready << true
          start.pop
          action.call(booking)
        rescue Booking::InvalidTransition
          nil
        end
      end
    end

    actions.size.times { ready.pop(timeout: 5) || flunk("The booking could not be loaded") }
    actions.size.times { start << true }
    threads.each(&:value)
  end
end
