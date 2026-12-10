require "test_helper"
require_relative "../support/booking_test_helpers"

class CompleteBookingJobTest < ActiveJob::TestCase
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "auto-host@example.test")
    @cleaner = create_user(:cleaner, "auto-cleaner@example.test", price_per_cleaning: 100)
    @property = create_property(@host)
    @starts_at = Time.zone.local(2030, 1, 7, 10)
    create_availability(@cleaner, @starts_at.wday)
  end

  test "closes an accepted no-show at the scheduled end, expires a pending request and can run twice" do
    booking = request.accept!
    travel_to(booking.starts_at - 31.minutes) { booking.start! }
    pending_request = booking.cleaning_start_requests.sole
    travel_to(booking.ends_at - 1.second) { CompleteBookingJob.perform_now(booking.id) }
    assert booking.reload.accepted?
    assert pending_request.reload.pending?

    travel_to(booking.ends_at) { CompleteBookingJob.perform_now(booking.id) }
    travel_to(booking.ends_at + 30.minutes) { CompleteBookingJob.perform_now(booking.id) }

    assert booking.reload.completed?
    assert booking.completed_automatic?
    assert_equal booking.ends_at, booking.completed_at
    assert_nil booking.started_at
    assert_equal [false], booking.tasks.distinct.pluck(:done)
    assert pending_request.reload.expired?
    assert_equal booking.ends_at, pending_request.resolved_at
  end

  test "closes an in-progress booking without filling in the checklist or replacing the start time" do
    booking = request.accept!
    marked_task = booking.tasks.first
    travel_to(booking.starts_at) do
      booking.start!
      marked_task.complete!
    end
    travel_to(booking.ends_at + 1.minute) { CompleteBookingJob.perform_now(booking.id) }

    assert booking.reload.completed_automatic?
    assert_equal booking.starts_at, booking.started_at
    assert_equal booking.ends_at, booking.completed_at
    assert_equal [marked_task.id], booking.tasks.where(done: true).pluck(:id)
    assert_equal booking.starts_at, marked_task.reload.completed_at
  end

  test "preserves a declined request while closing its booking" do
    booking = request.accept!
    travel_to(booking.starts_at - 31.minutes) do
      start_request = booking.start!
      booking.decline_start_request!(start_request.id)
    end
    travel_to(booking.ends_at) { CompleteBookingJob.perform_now(booking.id) }

    assert booking.reload.completed_automatic?
    assert booking.cleaning_start_requests.sole.declined?
    assert_nil booking.started_at
  end

  test "leaves never-accepted, declined, cancelled and manually completed bookings alone" do
    pending = request
    declined = request(@starts_at + 1.hour).tap(&:decline!)
    cancelled = request(@starts_at + 2.hours).tap(&:cancel!)
    completed = request(@starts_at + 3.hours).accept!
    travel_to(completed.starts_at) do
      completed.start!
      completed.tasks.each(&:complete!)
      completed.complete!
    end

    travel_to(completed.ends_at) do
      [pending, declined, cancelled, completed].each { |booking| CompleteBookingJob.perform_now(booking.id) }
    end

    assert pending.reload.pending?
    assert declined.reload.declined?
    assert cancelled.reload.cancelled?
    assert completed.reload.completed_manual?
    assert_equal completed.starts_at, completed.completed_at
  end

  test "the recurring job picks up existing overdue reservations without scheduled jobs" do
    existing = request.accept!
    upcoming = request(@starts_at + 3.hours).accept!
    ignored = request(@starts_at + 1.hour)
    clear_enqueued_jobs

    travel_to(upcoming.starts_at - 1.second) do
      assert_enqueued_jobs 1, only: CompleteBookingJob do
        assert_enqueued_with(job: CompleteBookingJob, args: [existing.id]) do
          ReconcileOverdueBookingsJob.perform_now
        end
      end
      perform_enqueued_jobs(only: CompleteBookingJob)
    end

    assert existing.reload.completed_automatic?
    assert upcoming.reload.accepted?
    assert ignored.reload.pending?
  end

  private

  def request(starts_at = @starts_at)
    request_booking(host: @host, cleaner: @cleaner, property: @property,
                    starts_at: starts_at, ends_at: starts_at + 1.hour)
  end
end
