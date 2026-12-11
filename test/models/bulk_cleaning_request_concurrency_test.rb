require "test_helper"
require_relative "../support/booking_test_helpers"

class BulkCleaningRequestConcurrencyTest < ActiveSupport::TestCase
  include BookingTestHelpers

  self.use_transactional_tests = false

  setup do
    @host = create_user(:host, "bulk-concurrency-host@example.test")
    @property = create_property(@host)
    @cleaner = create_user(:cleaner, "bulk-concurrency-cleaner@example.test", price_per_cleaning: 125)
    @starts = (ScheduleClock.today + 2).in_time_zone + 10.hours
    create_availability(@cleaner, @starts.wday)
  end

  teardown do
    Booking.where(property: @property).destroy_all if @property
    @property&.destroy!
    @cleaner&.reload&.destroy!
    @competing_cleaner&.reload&.destroy!
    @host&.destroy!
  end

  test "a simultaneous duplicate submission writes one batch" do
    send_batch = -> { submit_batch }
    results = concurrently(send_batch, send_batch)

    assert_equal(1, results.count { |result| result == :sent })
    duplicate = results.find { |result| result.is_a?(BulkCleaningRequest::Invalid) }
    assert_match(/just sent/, duplicate.message)
    assert_equal 2, @property.bookings.count
  end

  test "a concurrent acceptance either wins before the batch or releases the overlapping pending request" do
    @competing_cleaner = create_user(:cleaner, "bulk-competing-cleaner@example.test", price_per_cleaning: 125)
    create_availability(@competing_cleaner, @starts.wday)
    existing = request_booking(host: @host, cleaner: @competing_cleaner, property: @property,
                               starts_at: @starts + 1.hour, ends_at: @starts + 2.hours)
    results = concurrently(-> { submit_batch }, -> { Booking.find(existing.id).accept! })

    assert existing.reload.accepted?
    requests = @property.bookings.where.not(id: existing.id)
    if results.first == :sent
      assert_equal %w[pending cancelled], requests.order(:starts_at).pluck(:status)
    else
      assert_instance_of BulkCleaningRequest::Invalid, results.first
      assert_empty requests
    end
  end

  private

  def submit_batch
    entries = [@starts, @starts + 1.hour].map do |start|
      { cleaner_id: @cleaner.id, starts_at: start, ends_at: start + 1.hour }
    end
    BulkCleaningRequest.new(host: User.find(@host.id), property: Property.find(@property.id), entries: entries).call
    :sent
  rescue BulkCleaningRequest::Invalid => e
    e
  end

  def concurrently(*operations)
    ready = Queue.new
    start = Queue.new
    threads = operations.map do |operation|
      Thread.new do
        Booking.with_connection do
          ready << true
          start.pop
          operation.call
        end
      end
    end
    operations.size.times { ready.pop(timeout: 5) || flunk("Could not open the database connection") }
    operations.size.times { start << true }
    threads.map(&:value)
  end
end
