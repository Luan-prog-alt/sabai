require "test_helper"
require_relative "../support/booking_test_helpers"

class ReservationTest < ActiveSupport::TestCase
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "ana.host@sabai.test")
    @studio = create_property(@host, name: "Copacabana Studio", address: "Rua Exemplo, 100, ap 301")
    @apartment = create_property(@host, name: "Ipanema Two Bedroom", address: "Rua Modelo, 250, ap 502")
    @check_out = (ScheduleClock.today + 2).in_time_zone + 11.hours
  end

  test "validates reservation ownership, source and chronological times" do
    reservation = @studio.reservations.build(check_in_at: @check_out - 2.days, check_out_at: @check_out)

    assert reservation.valid?
    assert_equal "demo", reservation.source

    reservation.assign_attributes(property: nil, check_out_at: @check_out - 2.days, source: "external")
    assert_not reservation.valid?
    assert_equal %i[check_out_at property source], reservation.errors.attribute_names.sort

    reservation.check_in_at = "invalid"
    assert_not reservation.valid?
    assert_includes reservation.errors.attribute_names, :check_in_at
  end

  test "validates property calendar settings and calculates the turnover window" do
    reservation = @studio.reservations.build(check_in_at: @check_out - 1.day, check_out_at: @check_out)

    assert_equal [900, 660, 120, 30], [@studio.check_in_minute, @studio.check_out_minute,
                                       @studio.cleaning_duration_minutes, @studio.cleaning_buffer_minutes]
    assert reservation.turnover_fits_before?(@check_out + 150.minutes)
    assert_not reservation.turnover_fits_before?(@check_out + 149.minutes)
    assert_not reservation.turnover_fits_before?(@check_out - 1.hour)

    @studio.assign_attributes(check_in_minute: 1440, check_out_minute: -1,
                              cleaning_duration_minutes: 0, cleaning_buffer_minutes: -1)
    assert_not @studio.valid?
    assert_equal %i[check_in_minute check_out_minute cleaning_buffer_minutes cleaning_duration_minutes],
                 @studio.errors.attribute_names.sort
  end

  test "seed is explicit, preserves existing data and keeps the scenarios across repeated runs" do
    cleaner = create_user(:cleaner, "diego.cleaner@sabai.test", price_per_cleaning: 125)
    create_availability(cleaner, @check_out.wday)
    cleaning = Booking.request!(
      host: @host, cleaner: cleaner, property: @apartment,
      attributes: { starts_at: @check_out, ends_at: @check_out + 2.hours, note: "Guests arrive at 4pm." }
    )
    reservation = @apartment.reservations.build(check_out_at: @check_out)

    assert_empty reservation.confirmed_cleanings
    cleaning.accept!
    assert_equal [cleaning], reservation.confirmed_cleanings
    assert_empty @studio.reservations.build(check_out_at: @check_out).confirmed_cleanings

    existing = @studio.reservations.create!(check_in_at: @check_out - 3.days, check_out_at: @check_out - 2.days)
    original_bookings = Booking.order(:id).map(&:attributes)
    original_properties = Property.order(:id).map(&:attributes)
    seed_path = Rails.root.join("db/seeds/host_calendar_demo.rb")

    assert_difference("Reservation.count", 6) { load seed_path }
    seeded = Reservation.order(:id).map(&:attributes)
    travel 1.day do
      assert_no_difference("Reservation.count") { load seed_path }
    end

    assert_equal seeded, Reservation.order(:id).map(&:attributes)
    assert_equal original_bookings, Booking.order(:id).map(&:attributes)
    assert_equal original_properties, Property.order(:id).map(&:attributes)
    assert_nil existing.reload.demo_key

    confirmed = @apartment.reservations.find_by!(demo_key: "confirmed-cleaning")
    multi_day = @studio.reservations.find_by!(demo_key: "multi-day")
    parallel_stay = @apartment.reservations.find_by!(demo_key: "parallel-stay")
    sufficient = @studio.reservations.find_by!(demo_key: "turnover-sufficient")
    conflict = @studio.reservations.find_by!(demo_key: "turnover-conflict")
    same_day = @apartment.reservations.find_by!(demo_key: "same-day-stay")

    assert_equal [cleaning], confirmed.confirmed_cleanings
    assert_empty multi_day.confirmed_cleanings
    assert_operator multi_day.check_out_at.to_date, :>, multi_day.check_in_at.to_date + 1
    assert_operator parallel_stay.check_in_at, :<, multi_day.check_out_at
    assert_equal multi_day.check_out_at.to_date, sufficient.check_in_at.to_date
    assert multi_day.turnover_fits_before?(sufficient.check_in_at)
    assert_equal sufficient.check_out_at.to_date, conflict.check_in_at.to_date
    assert_not sufficient.turnover_fits_before?(conflict.check_in_at)
    assert_equal "13:00", sufficient.check_out_at.strftime("%H:%M")
    assert_equal "15:00", conflict.check_in_at.strftime("%H:%M")
    assert_equal same_day.check_in_at.to_date, same_day.check_out_at.to_date
    assert_empty same_day.confirmed_cleanings

    assert_legacy_turnover_update(seed_path, sufficient, conflict)
    assert_equal original_properties, Property.order(:id).map(&:attributes)
    assert_equal original_bookings, Booking.order(:id).map(&:attributes)
  end

  private

  def assert_legacy_turnover_update(seed_path, departing, arriving)
    departing.update!(check_out_at: departing.check_out_at.change(hour: 12))
    arriving.update!(check_in_at: arriving.check_in_at.change(hour: 9))
    legacy = Reservation.order(:id).map(&:attributes)
    assert_no_difference("Reservation.count") { load seed_path }
    changed_ids = Reservation.order(:id).map(&:attributes).zip(legacy).filter_map do |current, old|
      current["id"] if current != old
    end
    assert_equal [departing.id, arriving.id].sort, changed_ids
    assert_equal "13:00", departing.reload.check_out_at.strftime("%H:%M")
    assert_equal "15:00", arriving.reload.check_in_at.strftime("%H:%M")
  end
end
