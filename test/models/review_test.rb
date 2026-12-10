require "test_helper"
require_relative "../support/booking_test_helpers"

class ReviewTest < ActiveSupport::TestCase
  include BookingTestHelpers

  setup do
    host = create_user(:host, "host@example.test")
    cleaner = create_user(:cleaner, "cleaner@example.test", price_per_cleaning: 125)
    starts_at = Time.zone.local(2030, 1, 7, 10)
    create_availability(cleaner, starts_at.wday)
    @booking = request_booking(
      host: host, cleaner: cleaner, property: create_property(host),
      starts_at: starts_at, ends_at: starts_at + 2.hours
    ).accept!
    travel_to(@booking.ends_at) { @booking.complete_automatically! }
  end

  test "a booking has one review with a rating from 1 to 5" do
    review = Review.create!(booking: @booking, rating: 5, comment: "Spotless.")

    assert_equal review, @booking.reload.review
  end

  test "rating outside 1 to 5 is invalid" do
    [nil, 0, 6].each do |rating|
      review = Review.new(booking: @booking, rating: rating)

      assert_not review.valid?, "rating #{rating.inspect} should be invalid"
      assert review.errors[:rating].any?
    end
  end

  test "an unfinished booking cannot be reviewed" do
    @booking.update!(status: :accepted)
    review = Review.new(booking: @booking, rating: 5)

    assert_not review.valid?
    assert_includes review.errors[:booking], "must be completed before it can be reviewed"
  end

  test "a booking cannot be reviewed twice" do
    Review.create!(booking: @booking, rating: 4)
    second = Review.new(booking: @booking, rating: 5)

    assert_not second.valid?
    assert second.errors[:booking_id].any?
  end

  test "the database rejects an out-of-range rating even without validations" do
    review = Review.new(booking: @booking, rating: 6)

    assert_raises(ActiveRecord::StatementInvalid) { review.save(validate: false) }
  end

  test "destroying the booking destroys its review" do
    Review.create!(booking: @booking, rating: 3)

    assert_difference("Review.count", -1) { @booking.destroy! }
  end
end
