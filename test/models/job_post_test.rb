require "test_helper"
require_relative "../support/job_board_test_helpers"

class JobPostTest < ActiveSupport::TestCase
  include JobBoardTestHelpers

  setup { setup_job_board }

  test "a valid job post starts open" do
    assert create_job_post.open?
  end

  test "needs a future start, an end on the same day and a positive price" do
    assert_not build_post(starts_at: 1.day.ago, ends_at: 1.day.ago + 2.hours).valid?
    assert_not build_post(ends_at: @starts_at - 1.hour).valid?
    assert_not build_post(ends_at: @starts_at + 1.day).valid?
    assert_not build_post(suggested_price: 0).valid?
  end

  test "the property must belong to a host" do
    assert_not JobPost.new(property: Property.new(user: @cleaner), starts_at: @starts_at,
                           ends_at: @starts_at + 2.hours, suggested_price: 100).valid?
  end

  test "fits only cleaners who are free in that window" do
    job_post = create_job_post
    busy = create_user(:cleaner, "busy@example.test")

    assert job_post.fits?(@cleaner)
    assert_not job_post.fits?(busy)
  end

  test "hiring creates an accepted booking at the proposed price" do
    job_post = create_job_post(note: "Bring linen.")
    application = apply_to(job_post, @cleaner, 90)

    booking = job_post.hire!(application)

    assert booking.accepted?
    assert_equal @cleaner, booking.cleaner
    assert_equal 90, booking.price
    assert_equal "Bring linen.", booking.note
    assert job_post.reload.filled?
    assert_equal booking, job_post.booking
    assert application.reload.accepted?
  end

  test "hiring one applicant rejects the others" do
    job_post = create_job_post
    chosen = apply_to(job_post, @cleaner, 95)
    other = apply_to(job_post, @rival, 120)

    job_post.hire!(chosen)

    assert other.reload.rejected?
  end

  test "hiring fails if the applicant's professional profile has since become incomplete" do
    job_post = create_job_post
    application = apply_to(job_post, @cleaner, 95)
    @cleaner.update!(price_per_cleaning: 0)

    assert_no_difference(["Booking.count", "Task.count"]) do
      error = assert_raises(ActiveRecord::RecordInvalid) { job_post.hire!(application) }
      assert_includes error.record.errors[:cleaner], "must have a complete professional profile"
    end
    assert_predicate job_post.reload, :open?
    assert_predicate application.reload, :pending?
  end

  test "a job can be filled only once" do
    job_post = create_job_post
    first = apply_to(job_post, @cleaner, 95)
    second = apply_to(job_post, @rival, 120)
    job_post.hire!(first)

    assert_raises(JobPost::NotOpen) { job_post.hire!(second) }
    assert_equal 1, Booking.count
  end

  test "a pending request elsewhere does not stop a cleaner from applying or being hired" do
    job_post = create_job_post
    other_property = create_property(@host, name: "Other apartment")
    request_booking(host: @host, cleaner: @cleaner, property: other_property,
                    starts_at: @starts_at, ends_at: @starts_at + 2.hours)

    assert job_post.fits?(@cleaner)
    booking = job_post.hire!(apply_to(job_post, @cleaner, 95))

    assert booking.accepted?
    assert job_post.reload.filled?
    assert Booking.where(property: other_property).sole.declined?
  end

  test "when a cleaner confirms another cleaning, their pending application for that time is released" do
    job_post = create_job_post
    application = apply_to(job_post, @cleaner, 95)
    rival_application = apply_to(job_post, @rival, 120)
    later = create_job_post(starts_at: @starts_at + 3.hours, ends_at: @starts_at + 5.hours)
    later_application = apply_to(later, @cleaner, 95)
    other_property = create_property(@host, name: "Other apartment")
    request_booking(host: @host, cleaner: @cleaner, property: other_property,
                    starts_at: @starts_at, ends_at: @starts_at + 2.hours).accept!

    assert application.reload.rejected?
    assert rival_application.reload.pending?, "other cleaners keep their applications"
    assert later_application.reload.pending?, "applications for another time stay"
    error = assert_raises(JobPost::NotOpen) { job_post.hire!(application) }
    assert_equal "This application is no longer pending", error.message
    assert job_post.reload.open?
    assert_equal 1, Booking.count
  end

  test "being hired for one job releases the cleaner's application to another job at the same time" do
    job_post = create_job_post
    other_property = create_property(@host, name: "Other apartment")
    same_time = create_job_post(property: other_property)
    application = apply_to(job_post, @cleaner, 95)
    same_time_application = apply_to(same_time, @cleaner, 100)

    job_post.hire!(application)

    assert application.reload.accepted?
    assert same_time_application.reload.rejected?
    assert same_time.reload.open?
  end

  test "a hire that fails leaves the job, the application and the bookings as they were" do
    job_post = create_job_post
    application = apply_to(job_post, @cleaner, 95)
    @cleaner.availabilities.destroy_all

    assert_raises(ActiveRecord::RecordInvalid) { job_post.hire!(application) }
    assert job_post.reload.open?
    assert application.reload.pending?
    assert_equal 0, Booking.count
  end

  test "cancelling closes the job and rejects pending applications" do
    job_post = create_job_post
    application = apply_to(job_post, @cleaner, 95)

    job_post.cancel!

    assert job_post.cancelled?
    assert application.reload.rejected?
    assert_raises(JobPost::NotOpen) { job_post.cancel! }
  end

  test "a regular booking still takes the cleaner's own price" do
    booking = request_booking(host: @host, cleaner: @cleaner, property: @property,
                              starts_at: @starts_at, ends_at: @starts_at + 2.hours)

    assert_equal 95, booking.price
  end

  private

  def build_post(**attributes)
    JobPost.new({ property: @property, starts_at: @starts_at, ends_at: @starts_at + 2.hours,
                  suggested_price: 100 }.merge(attributes))
  end
end
