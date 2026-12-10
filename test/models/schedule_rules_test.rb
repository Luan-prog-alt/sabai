require "test_helper"
require_relative "../support/job_board_test_helpers"

# Regras de data: nada no passado e no máximo 12 meses à frente, para pedido, vaga e aceite.
class ScheduleRulesTest < ActiveSupport::TestCase
  include JobBoardTestHelpers

  NOON = Time.zone.local(2027, 3, 1, 12)

  setup do
    travel_to NOON
    setup_job_board
    (0..6).each { |wday| create_availability(@cleaner, wday) unless @cleaner.availabilities.exists?(wday: wday) }
  end

  test "a request needs a start time that is still ahead, down to the minute" do
    assert_equal ["can't be in the past"], invalid_booking(NOON).errors[:starts_at]
    assert_equal ["can't be in the past"], invalid_booking(NOON - 1.minute).errors[:starts_at]
    assert book(NOON + 1.minute).pending?
  end

  test "a request can be made up to 12 months ahead and not a minute more" do
    with_schedule(max_advance: 12.months) do
      assert_equal ["can't be more than 12 months from now"], invalid_booking(NOON + 12.months + 1.minute).errors[:starts_at]
      assert book(NOON + 12.months - 2.hours).pending?
    end
  end

  test "a job post follows the same two limits" do
    with_schedule(max_advance: 12.months) do
      past = JobPost.new(job_attributes(NOON - 1.hour))
      far = JobPost.new(job_attributes(NOON + 13.months))

      assert_not past.valid?
      assert_equal ["can't be in the past"], past.errors[:starts_at]
      assert_not far.valid?
      assert_equal ["can't be more than 12 months from now"], far.errors[:starts_at]
      assert JobPost.new(job_attributes(NOON + 11.months)).valid?
    end
  end

  test "a request cannot be accepted after its start time, and stays pending" do
    booking = book(NOON + 2.hours)

    travel_to(NOON + 2.hours) do
      error = assert_raises(Booking::InvalidTransition) { booking.accept! }

      assert_equal "The time for this cleaning has already passed, so it can no longer be accepted", error.message
      assert booking.reload.pending?
    end
  end

  test "a request is still accepted one minute before it starts" do
    booking = book(NOON + 2.hours)

    travel_to(NOON + 2.hours - 1.minute) { assert booking.accept!.accepted? }
  end

  test "a job whose time has passed takes no application and no hire" do
    job_post = create_job_post(starts_at: NOON + 2.hours, ends_at: NOON + 4.hours)
    application = apply_to(job_post, @cleaner, 95)

    travel_to(NOON + 3.hours) do
      assert_raises(ActiveRecord::RecordInvalid) { apply_to(job_post, @rival, 90) }
      error = assert_raises(JobPost::NotOpen) { job_post.hire!(application) }

      assert_equal "The time for this job has already passed", error.message
      assert_not_includes JobPost.upcoming, job_post
      assert_equal 0, Booking.count
    end
  end

  test "the clock is the one on the wall in Brasilia: 18:00 UTC is 15:00 for the rules" do
    with_schedule(time_zone: "Brasilia") do
      travel_to(Time.utc(2027, 3, 1, 18)) do
        assert_equal Time.zone.local(2027, 3, 1, 15), ScheduleClock.now
        assert book(Time.zone.local(2027, 3, 1, 16)).pending?, "16:00 typed at 15:00 is still ahead"
        assert_equal ["can't be in the past"], invalid_booking(Time.zone.local(2027, 3, 1, 14)).errors[:starts_at]
      end
    end
  end

  test "late in the evening in Brasilia it is still the same day for the rules" do
    with_schedule(time_zone: "Brasilia") do
      travel_to(Time.utc(2027, 3, 2, 1, 30)) do
        assert_equal Date.new(2027, 3, 1), ScheduleClock.today
      end
    end
  end

  private

  def book(starts_at)
    request_booking(host: @host, cleaner: @cleaner, property: @property, starts_at: starts_at, ends_at: starts_at + 1.hour)
  end

  def invalid_booking(starts_at)
    assert_raises(ActiveRecord::RecordInvalid) { book(starts_at) }.record
  end

  def job_attributes(starts_at)
    { property: @property, starts_at: starts_at, ends_at: starts_at + 2.hours, suggested_price: 100 }
  end

  def with_schedule(time_zone: "UTC", max_advance: 10.years)
    settings = Rails.configuration.x
    original = [settings.schedule_time_zone, settings.schedule_max_advance]
    settings.schedule_time_zone = time_zone
    settings.schedule_max_advance = max_advance
    yield
  ensure
    settings.schedule_time_zone, settings.schedule_max_advance = original
  end
end
