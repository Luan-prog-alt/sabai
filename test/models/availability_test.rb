require "test_helper"

class AvailabilityTest < ActiveSupport::TestCase
  setup do
    @cleaner = User.create!(
      role: :cleaner,
      email: "available@example.test",
      password: "password",
      name: "A Cleaner",
      neighborhoods: "Downtown",
      price_per_cleaning: 100
    )
  end

  test "weekly availability must have an increasing time range" do
    availability = Availability.new(
      user: @cleaner,
      wday: 1,
      starts_at: Time.zone.parse("17:00"),
      ends_at: Time.zone.parse("09:00")
    )

    assert_not availability.valid?
    assert_includes availability.errors[:ends_at], "must be after the start time"
  end

  test "available_for returns active cleaners whose weekly window covers the request" do
    starts_at = Time.zone.local(2030, 1, 7, 10)
    ends_at = starts_at + 2.hours
    Availability.create!(
      user: @cleaner,
      wday: starts_at.wday,
      starts_at: Time.zone.parse("08:00"),
      ends_at: Time.zone.parse("18:00")
    )

    assert_includes User.available_for(starts_at, ends_at), @cleaner
    assert_empty User.available_for(starts_at, ends_at + 8.hours)
  end

  test "available_for excludes cleaners with an overlapping confirmed booking, not a pending one" do
    host = User.create!(role: :host, email: "host@example.test", password: "password", name: "Host")
    property = Property.create!(
      user: host,
      name: "Apartment",
      address: "100 Main Street",
      neighborhood: "Downtown",
      bedrooms: 1,
      bathrooms: 1
    )
    starts_at = Time.zone.local(2030, 1, 7, 10)
    ends_at = starts_at + 2.hours
    Availability.create!(
      user: @cleaner,
      wday: starts_at.wday,
      starts_at: Time.zone.parse("08:00"),
      ends_at: Time.zone.parse("18:00")
    )
    booking = Booking.create!(
      cleaner: @cleaner,
      property: property,
      starts_at: starts_at,
      ends_at: ends_at,
      price: 100
    )

    assert_includes User.available_for(starts_at, ends_at), @cleaner

    booking.accept!

    assert_not_includes User.available_for(starts_at, ends_at), @cleaner
  end
end
