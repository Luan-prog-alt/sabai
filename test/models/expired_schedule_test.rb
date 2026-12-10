require "test_helper"
require_relative "../support/job_board_test_helpers"

class ExpiredScheduleTest < ActiveSupport::TestCase
  include JobBoardTestHelpers

  setup do
    setup_job_board
    @ends_at = @starts_at + 2.hours
  end

  test "a pending request is declined once its start time arrives, and not a minute before" do
    booking = book(@property)

    travel_to(@starts_at - 1.minute) { ExpiredSchedule.close! }
    assert booking.reload.pending?

    travel_to(@starts_at) { ExpiredSchedule.close! }
    assert booking.reload.declined?
  end

  test "only pending requests are closed: every other status stays as it is" do
    accepted = book(@property).accept!
    cancelled = book(create_property(@host, name: "Second"), cleaner: @rival)
    cancelled.cancel!
    in_progress = book(create_property(@host, name: "Third"), starts_at: @starts_at + 3.hours).accept!
    travel_to(in_progress.starts_at) { in_progress.start! }

    travel_to(@starts_at + 1.day) { ExpiredSchedule.close! }

    assert accepted.reload.accepted?
    assert cancelled.reload.cancelled?
    assert in_progress.reload.in_progress?
  end

  test "an open job is cancelled once its time arrives, and its pending applications are rejected" do
    job_post = create_job_post
    pending = apply_to(job_post, @cleaner, 95)
    withdrawn = apply_to(job_post, @rival, 120)
    withdrawn.withdraw!
    upcoming = create_job_post(starts_at: @starts_at + 2.days, ends_at: @ends_at + 2.days)

    travel_to(@starts_at + 1.minute) { ExpiredSchedule.close! }

    assert job_post.reload.cancelled?
    assert pending.reload.rejected?
    assert withdrawn.reload.withdrawn?
    assert upcoming.reload.open?
  end

  test "a filled job and its booking are left alone" do
    job_post = create_job_post
    booking = job_post.hire!(apply_to(job_post, @cleaner, 95))

    travel_to(@starts_at + 1.day) { ExpiredSchedule.close! }

    assert job_post.reload.filled?
    assert booking.reload.accepted?
  end

  test "running it twice, or with nothing to close, changes nothing and raises nothing" do
    booking = book(@property)

    travel_to(@starts_at + 1.minute) do
      2.times { ExpiredSchedule.close! }
    end

    assert booking.reload.declined?
    assert_nothing_raised { ExpiredSchedule.close! }
  end

  private

  def book(property, cleaner: @cleaner, starts_at: @starts_at)
    request_booking(host: @host, cleaner: cleaner, property: property, starts_at: starts_at, ends_at: starts_at + 2.hours)
  end
end
