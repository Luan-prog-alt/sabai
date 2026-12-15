require "test_helper"
require_relative "../support/booking_test_helpers"

class HostBookingTimelineTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "timeline-host@example.test")
    @cleaner = create_user(:cleaner, "timeline-cleaner@example.test")
    @property = create_property(@host, cleaning_checklist: "Kitchen\nBathroom")
    @start = Time.zone.local(2030, 1, 8, 10)
    create_availability(@cleaner, @start.wday)
    @booking = Booking.request!(host: @host, cleaner: @cleaner, property: @property,
                                attributes: { starts_at: @start, ends_at: @start + 1.hour })
    sign_in @host
  end

  test "a pending request shows requested as the current step" do
    get host_booking_path(@booking)

    assert_equal %w[current todo todo todo], timeline_states
    assert_select "#booking-timeline + ol li[aria-current=step]", text: /Requested/
  end

  test "a cleaning in progress shows the steps already reached" do
    start_on_scheduled_day(@booking.accept!)

    get host_booking_path(@booking)

    assert_equal %w[done done current todo], timeline_states
  end

  test "a completed cleaning marks every step as done" do
    start_on_scheduled_day(@booking.accept!)
    travel_to(@start + 10.minutes) { @booking.tasks.each(&:complete!) }
    travel_to(@start + 20.minutes) { @booking.complete! }

    get host_booking_path(@booking)

    assert_equal %w[done done done done], timeline_states
  end

  test "a declined request stops the timeline after the request" do
    @booking.decline!

    get host_booking_path(@booking)

    assert_equal %w[done stopped], timeline_states
    assert_select "#booking-timeline + ol li[data-state=stopped]", text: /Declined/
  end

  test "the host page refreshes when the cleaner marks a checklist item" do
    start_on_scheduled_day(@booking.accept!)
    task = @booking.tasks.first
    stream = Turbo::StreamsChannel.send(:stream_name_from, [@host, :booking_lifecycle])

    payloads = capture_broadcasts(stream) { travel_to(@start + 10.minutes) { task.complete! } }

    assert_equal 1, payloads.size
    assert_includes payloads.first, 'action="refresh"'
    assert_not_includes payloads.first, task.description
    assert_no_broadcasts(stream) { travel_to(@start + 11.minutes) { task.complete! } }
  end

  private

  def timeline_states
    css_select("#booking-timeline + ol li").map { |item| item["data-state"] }
  end
end
