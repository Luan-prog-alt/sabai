require "test_helper"
require_relative "../support/rating_test_helpers"

class DemoReviewDatasetTest < ActiveSupport::TestCase
  include RatingTestHelpers

  setup do
    travel_to Time.zone.local(2026, 12, 15, 15)
    @fabio = demo_cleaner("fabio", "Fabio Nunes")
    @carla = demo_cleaner("carla", "Carla Mendes")
    @same_name = create_user(:cleaner, "other@example.test", name: "Fabio Nunes")

    ana = create_user(:host, "ana.host@sabai.test")
    @property = create_property(ana, name: "Copacabana Studio")
    @reservation = @property.reservations.create!(source: "demo", check_in_at: 5.days.from_now,
                                                  check_out_at: 7.days.from_now)
    @future = request_booking(host: ana, cleaner: @fabio, property: @property,
                              starts_at: 1.day.from_now, ends_at: 1.day.from_now + 1.hour)
    @legacy = completed_review(@carla, property: @property, note: "Ratings demo: historical cleaning.")
    @legitimate = completed_review(@fabio, property: @property, note: "A regular cleaning")
  end

  test "dry run describes planned counts in priority order without writing records" do
    assert_no_changes -> { [User.count, Property.count, Booking.count, Task.count, Review.count] } do
      output, = capture_io { DemoReviewDataset.new.run }
      assert_match(%r{dry run.*6 new hosts/properties}, output)
      assert_match(/fabio.*0 verified, 8 to add.*carla.*1 verified, 7 to add/m, output)
    end
  end

  test "apply is isolated, adds chronological reviews and can be rerun safely" do
    protected_records = [@property, @reservation, @future, @legacy, @legitimate, *@fabio.availabilities]
    original_attributes = protected_records.map(&:attributes)

    assert_difference({ "User.count" => 6, "Property.count" => 6, "Booking.count" => 15, "Review.count" => 15 }) do
      capture_io { DemoReviewDataset.new.run(apply: true) }
    end
    assert_equal(original_attributes, protected_records.map { |record| record.reload.attributes })
    assert_empty @same_name.reviews

    new_bookings = Booking.where.not(id: [@future.id, @legacy.booking_id, @legitimate.booking_id])
    assert_equal 15, new_bookings.joins(:review).distinct.count("reviews.comment")
    new_bookings.includes(:review, :tasks, :property).each do |booking|
      assert booking.completed_manual?
      assert booking.tasks.all?(&:done?)
      assert booking.review.valid?
      assert_equal 2026, booking.starts_at.year
      assert_equal 2026, booking.review.created_at.year
      assert_operator booking.created_at, :<, booking.started_at
      assert_operator booking.started_at, :<, booking.completed_at
      assert_operator booking.completed_at, :<, booking.review.created_at
      assert_match(/\Arev02-host-[1-6]@sabai\.test\z/, booking.host.email)
      assert_no_match(/Demo:/, booking.review.comment)
    end

    assert_no_changes -> { [User.count, Property.count, Booking.count, Task.count, Review.count] } do
      capture_io { DemoReviewDataset.new.run(apply: true) }
    end
  end

  test "rejects a reserved email already used by a different account" do
    create_user(:host, "rev02-host-1@sabai.test", name: "Another Host")

    assert_no_changes -> { [User.count, Property.count, Booking.count, Review.count] } do
      assert_raises(ArgumentError) { DemoReviewDataset.new.run(apply: true) }
    end
  end

  test "the rake entry point's database safeguard rejects the test environment" do
    error = assert_raises(ArgumentError) { DemoReviewDataset.verify_local_database! }
    assert_match(/requires sabai_development/, error.message)
  end

  private

  def demo_cleaner(slug, name)
    create_user(:cleaner, "#{slug}.cleaner@sabai.test", name: name).tap do |cleaner|
      (0..6).each { |day| create_availability(cleaner, day) }
    end
  end

  def completed_review(cleaner, property:, note:)
    slot = 2.days.from_now.change(hour: 11)
    booking = property.bookings.create!(cleaner: cleaner, note: note, status: :completed, completion_method: :manual,
                                        starts_at: slot, ends_at: slot + 1.hour)
    HistoricalDemoCleaning.backdate!(booking, slot - 1.week)
    booking.create_review!(rating: 5, comment: "Saved review")
  end
end
