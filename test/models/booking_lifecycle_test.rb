require "test_helper"
require_relative "../support/booking_test_helpers"

class BookingLifecycleTest < ActiveSupport::TestCase
  include BookingTestHelpers
  include ActiveJob::TestHelper

  setup do
    @host = create_user(:host, "lifecycle-host@example.test")
    @cleaner = create_user(:cleaner, "lifecycle-cleaner@example.test", price_per_cleaning: 125)
    @property = create_property(@host)
    @starts_at = Time.zone.local(2030, 1, 7, 10)
    @ends_at = @starts_at + 2.hours
    create_availability(@cleaner, @starts_at.wday)
  end

  [-10, 0, 30].each do |minutes|
    test "starts immediately at #{minutes} minutes from the scheduled start" do
      booking = request.accept!
      started_at = @starts_at + minutes.minutes

      travel_to(started_at) { booking.start! }

      assert booking.in_progress?
      assert_equal started_at, booking.started_at
      assert_empty booking.cleaning_start_requests
    end
  end

  [-11, 31, 119].each do |minutes|
    test "requests approval at #{minutes} minutes from the scheduled start" do
      booking = request.accept!
      requested_at = @starts_at + minutes.minutes

      travel_to(requested_at) { booking.start! }

      assert booking.accepted?
      assert_nil booking.started_at
      assert_equal requested_at, booking.cleaning_start_requests.pending.sole.requested_at
    end
  end

  test "a fraction of a second past the tolerance requires approval" do
    booking = request.accept!
    travel_to(@starts_at + 30.minutes + 0.5, with_usec: true) { booking.start! }
    assert booking.cleaning_start_requests.sole.pending?
  end

  test "start stays blocked at and after the scheduled end before the job runs" do
    booking = request.accept!

    [@ends_at, @ends_at + 1.second].each do |time|
      travel_to(time) { assert_raises(Booking::InvalidTransition) { booking.start! } }
    end

    assert_empty booking.cleaning_start_requests
    assert_nil booking.started_at
  end

  test "start stays blocked for a booking that is pending, cancelled or completed" do
    booking = request
    travel_to(@starts_at) { assert_raises(Booking::InvalidTransition) { booking.start! } }
    booking.cancel!
    travel_to(@starts_at) { assert_raises(Booking::InvalidTransition) { booking.start! } }

    confirmed = request.accept!
    travel_to(@ends_at) do
      confirmed.complete_automatically!
      assert_raises(Booking::InvalidTransition) { confirmed.start! }
    end
  end

  test "a pending request prevents another start even after entering the tolerance window" do
    booking = request.accept!
    travel_to(@starts_at - 31.minutes) { booking.start! }

    travel_to(@starts_at) do
      assert_no_difference "CleaningStartRequest.count" do
        assert_raises(Booking::InvalidTransition) { booking.start! }
      end
    end

    assert booking.accepted?
  end

  test "only the current pending request can be approved and its decision time becomes the start time" do
    booking = request.accept!
    travel_to(@starts_at - 31.minutes) do
      first = booking.start!
      booking.decline_start_request!(first.id)
      assert booking.accepted?
      assert first.reload.declined?
      assert_equal Time.current, first.resolved_at
    end

    approval_time = @starts_at + 35.minutes
    travel_to(@starts_at + 31.minutes) { booking.start! }
    first, second = booking.cleaning_start_requests.order(:id).to_a
    travel_to(approval_time) do
      assert_raises(Booking::InvalidTransition) { booking.approve_start_request!(first.id) }
      booking.approve_start_request!(second.id)
    end

    assert first.reload.declined?
    assert second.reload.approved?
    assert_equal approval_time, second.resolved_at
    assert_equal approval_time, booking.started_at
    assert booking.in_progress?
  end

  test "approval revalidates the scheduled day and end time" do
    booking = request.accept!
    travel_to(@starts_at - 31.minutes) { booking.start! }
    pending_request = booking.cleaning_start_requests.sole

    [@starts_at.beginning_of_day - 1.second, @ends_at, @ends_at + 1.second].each do |time|
      travel_to(time) { assert_raises(Booking::InvalidTransition) { booking.approve_start_request!(pending_request.id) } }
    end

    assert pending_request.reload.pending?
    assert_nil booking.started_at
  end

  [5.hours, 4.hours].each do |advance|
    test "cancellation is permitted #{advance.in_hours.to_i} hours before the start" do
      booking = request.accept!
      travel_to(@starts_at - advance) { booking.cancel! }
      assert booking.cancelled?
    end
  end

  test "voluntary cancellation stays blocked after the four-hour cutoff and after the start" do
    booking = request.accept!
    [@starts_at - 4.hours + 0.5, @starts_at + 1.minute].each do |time|
      travel_to(time, with_usec: true) do
        error = assert_raises(Booking::InvalidTransition) { booking.cancel! }
        assert_equal BookingTransitions::CANCELLATION_POLICY_MESSAGE, error.message
      end
    end
    travel_to(@starts_at) { booking.start! }
    assert_raises(Booking::InvalidTransition) { booking.cancel! }
    travel_to(@ends_at) { booking.complete_automatically! }
    assert_raises(Booking::InvalidTransition) { booking.cancel! }
  end

  test "a competing request is still cancelled within the four-hour cutoff" do
    other_cleaner = create_user(:cleaner, "other-lifecycle-cleaner@example.test")
    create_availability(other_cleaner, @starts_at.wday)
    competing = request_booking(host: @host, cleaner: other_cleaner, property: @property,
                                starts_at: @starts_at, ends_at: @ends_at)
    booking = request

    travel_to(@starts_at - 1.hour) { booking.accept! }

    assert competing.reload.cancelled?
  end

  test "cancellation expires an existing pending start request" do
    booking = request.accept!
    travel_to(@starts_at - 31.minutes) { booking.start! }
    pending_request = booking.cleaning_start_requests.sole

    # Simulate a booking whose scheduled window was moved before cancellation.
    booking.update_columns(starts_at: @starts_at + 1.day, ends_at: @ends_at + 1.day)
    travel_to(@starts_at) { booking.cancel! }

    assert pending_request.reload.expired?
    assert_equal @starts_at, pending_request.resolved_at
  end

  test "manual completion still requires every checklist item" do
    booking = request.accept!

    travel_to(@starts_at) do
      booking.start!
      assert_raises(Booking::InvalidTransition) { booking.complete! }
      assert booking.in_progress?
      booking.tasks.each(&:complete!)
      booking.complete!
    end

    assert booking.completed_manual?
    assert_equal @starts_at, booking.completed_at
  end

  test "the scheduled job uses the actual instant in the business time zone" do
    configuration = Rails.configuration.x
    previous_zone = configuration.schedule_time_zone
    configuration.schedule_time_zone = "Brasilia"
    booking = request
    actual_end = Time.utc(2030, 1, 7, 15)

    assert_enqueued_with(job: CompleteBookingJob, args: [booking.id], at: actual_end) { booking.accept! }
    travel_to(Time.utc(2030, 1, 7, 2, 59)) do
      assert_not booking.scheduled_day_reached?
      assert_raises(Booking::InvalidTransition) { booking.start! }
    end
    travel_to(Time.utc(2030, 1, 7, 12, 50)) do
      booking.start!
      assert booking.in_progress?
      assert_equal Time.current, booking.started_at
    end
    travel_to(actual_end) { CompleteBookingJob.perform_now(booking.id) }
    assert_equal actual_end, booking.reload.completed_at
  ensure
    configuration.schedule_time_zone = previous_zone
  end

  test "a booking created and accepted together also schedules its automatic completion" do
    booking = nil
    assert_enqueued_jobs 1, only: CompleteBookingJob do
      Booking.transaction { booking = request.accept! }
    end
    assert_enqueued_with(job: CompleteBookingJob, args: [booking.id], at: @ends_at)
  end

  private

  def request
    request_booking(host: @host, cleaner: @cleaner, property: @property, starts_at: @starts_at, ends_at: @ends_at)
  end
end
