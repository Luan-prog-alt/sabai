require "test_helper"
require_relative "../support/job_board_test_helpers"

class JobApplicationTest < ActiveSupport::TestCase
  include JobBoardTestHelpers

  setup do
    setup_job_board
    @job_post = create_job_post
  end

  test "a cleaner applies with a price" do
    application = apply_to(@job_post, @cleaner, 90)

    assert application.pending?
    assert_equal 90, application.proposed_price
  end

  test "a cleaner cannot apply twice to the same job" do
    apply_to(@job_post, @cleaner, 90)

    error = assert_raises(ActiveRecord::RecordInvalid) { apply_to(@job_post, @cleaner, 80) }
    assert_includes error.record.errors.full_messages, "You have already applied to this job"
    assert_equal 1, JobApplication.count
  end

  test "the price must be positive and the applicant must be a cleaner" do
    assert_raises(ActiveRecord::RecordInvalid) { apply_to(@job_post, @cleaner, 0) }
    assert_raises(ActiveRecord::RecordInvalid) { apply_to(@job_post, @host, 90) }
  end

  test "a cleaner without free time in the window cannot apply" do
    busy = create_user(:cleaner, "busy@example.test")

    error = assert_raises(ActiveRecord::RecordInvalid) { apply_to(@job_post, busy, 90) }
    assert_includes error.record.errors.full_messages, "You are not available at this time"
  end

  test "nobody applies to a closed job" do
    @job_post.cancel!

    error = assert_raises(ActiveRecord::RecordInvalid) { apply_to(@job_post, @cleaner, 90) }
    assert_includes error.record.errors.full_messages, "This job is no longer open"
  end

  test "an application can be withdrawn and sent again with a new price" do
    application = apply_to(@job_post, @cleaner, 90)
    application.withdraw!
    assert application.withdrawn?

    again = apply_to(@job_post, @cleaner, 85)

    assert_equal application.id, again.id
    assert again.pending?
    assert_equal 85, again.proposed_price
  end

  test "only a pending application can be withdrawn" do
    application = apply_to(@job_post, @cleaner, 90)
    @job_post.hire!(application)

    assert_raises(JobApplication::NotPending) { application.reload.withdraw! }
  end

  test "featured cleaners come first, then the lowest price" do
    third = create_user(:cleaner, "third@example.test", price_per_cleaning: 80)
    create_availability(third, @starts_at.wday)
    @rival.update!(payout_plan: "plus")
    apply_to(@job_post, @cleaner, 95)
    apply_to(@job_post, @rival, 120)
    apply_to(@job_post, third, 80)

    assert_equal [@rival, third, @cleaner], @job_post.job_applications.ranked.map(&:cleaner)
  end
end
