require "test_helper"
require_relative "../support/booking_test_helpers"

class DemoCalendarReplacementTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    travel_to ScheduleClock.instant(DemoCalendarDataset::DAY.in_time_zone - 2.days + 12.hours)
    @ana = create_user(:host, "ana.host@sabai.test")
    @fabio = create_user(:cleaner, "fabio.cleaner@sabai.test", neighborhoods: "Centro, Lapa")
    @diego = create_user(:cleaner, "diego.cleaner@sabai.test")
    [@fabio, @diego].each { |cleaner| create_availability(cleaner, DemoCalendarDataset::DAY.wday) }
  end

  test "retiring the legacy request enables the normal assistant replacement flow" do
    annex = create_property(@ana, name: "Estúdio do Arco", neighborhood: "Lapa", notes: DemoCalendarDataset::LABEL)
    annex.reservations.create!(check_in_at: Time.zone.local(2026, 12, 16, 15), check_out_at: demo_start)
    annex.reservations.create!(check_in_at: demo_start + 4.hours, check_out_at: demo_start + 3.days)
    legacy = annex.bookings.create!(cleaner: @fabio, starts_at: demo_start, ends_at: demo_start + 2.hours,
                                    note: DemoCalendarDataset::Replacement::LEGACY_NOTE)

    assert_no_changes -> { [legacy.reload.attributes, counts] } do
      output, = capture_io { DemoCalendarDataset::Replacement.new(annex, @fabio).preview }
      assert_includes output, "decline legacy booking ##{legacy.id}"
    end
    capture_io { DemoCalendarDataset::Replacement.correct_existing! }
    assert legacy.reload.declined?
    cancellation = annex.bookings.cancelled.sole
    assert_equal @diego, cancellation.cleaner
    assert Notification.exists?(recipient: @ana, actor: @diego, notifiable: cancellation,
                                event_key: "booking_cancelled_by_cleaner")
    assert_no_changes -> { counts } do
      capture_io { DemoCalendarDataset::Replacement.correct_existing! }
    end

    travel_to ScheduleClock.instant(demo_start - 4.hours)
    alert = replacement_alert(annex)
    assert alert
    assert_empty alert.subject.confirmed_cleanings
    assert_equal [demo_start, demo_start + 2.hours], alert.subject.suggested_cleaning_window
    active = @fabio.cleaner_bookings.where(status: Booking::ACTIVE_STATUSES)
    assert_empty active.overlapping(demo_start, demo_start + 2.hours)

    sign_in @ana
    get alert.path
    assert_response :success
    assert_select "input[name='start_time'][value='11:00']"
    assert_select "input[name='end_time'][value='13:00']"
    get new_host_property_booking_path(annex),
        params: { cleaning_date: DemoCalendarDataset::DAY.iso8601, start_time: "11:00", end_time: "13:00" }
    assert_response :success
    assert_select "input[name='booking[cleaner_id]'][value=?]", @fabio.id.to_s
    params = { cleaner_id: @fabio.id, starts_at: demo_start.iso8601, ends_at: (demo_start + 2.hours).iso8601 }
    post host_property_bookings_path(annex), params: { booking: params }
    replacement = annex.bookings.pending.sole
    assert_redirected_to host_booking_path(replacement)
    assert Notification.exists?(recipient: @fabio, actor: @ana, notifiable: replacement, event_key: "booking_requested")

    sign_in @fabio
    patch accept_cleaner_booking_path(replacement)
    assert_redirected_to cleaner_booking_path(replacement)
    assert replacement.reload.accepted?
    assert_nil replacement_alert(annex)
    assert HostCalendar.new(properties: @ana.properties, bookings: Booking.all, date: DemoCalendarDataset::DAY)
                       .cleanings(DemoCalendarDataset::DAY).include?(replacement)
    get cleaner_schedule_path(date: DemoCalendarDataset::DAY)
    assert_response :success
    assert_select "li#booking_#{replacement.id} h3 a[href^=?]", cleaner_booking_path(replacement), count: 1
  end

  private

  def demo_start
    DemoCalendarDataset::DAY.in_time_zone.change(hour: 11)
  end

  def replacement_alert(property)
    AssistantBriefing.new(@ana).alerts.find do |alert|
      alert.kind == :cleaning_needed && alert.subject.departure.property == property &&
        alert.subject.departure.check_out == demo_start
    end
  end

  def counts
    [Reservation, Booking, Task, Review, JobPost, Notification].map(&:count)
  end
end
