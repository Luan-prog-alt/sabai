require "test_helper"
require_relative "../support/booking_test_helpers"
require_relative "../support/embedding_test_helpers"

class DemoTimedCancellationTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers
  include EmbeddingTestHelpers

  TIMED = DemoCalendarDataset::TimedCancellation
  START = Time.zone.local(2026, 12, 18, 11)
  CONVERSATION = "a" * 24

  setup do
    travel_to ScheduleClock.instant(START - 2.days)
    @ana = create_user(:host, "ana.host@sabai.test")
    @fabio = create_user(:cleaner, "fabio.cleaner@sabai.test", neighborhoods: "Centro, Lapa")
    @diego = create_user(:cleaner, "diego.cleaner@sabai.test", neighborhoods: "Lapa")
    [@fabio, @diego].each { |cleaner| create_availability(cleaner, START.wday) }
    @property = create_property(@ana, name: "Estúdio do Arco", neighborhood: "Lapa", notes: DemoCalendarDataset::LABEL)
    @property.reservations.create!(check_in_at: START - 2.days, check_out_at: START)
    @property.reservations.create!(check_in_at: START + 4.hours, check_out_at: START + 3.days)
  end

  test "the dashboard timer cancels once and the existing recommendation prepares in a separate stream" do
    travel_to ScheduleClock.instant(START - 5.minutes - 10.seconds)
    booking = capture_io { @booking = TIMED.arm!(delay: 10) }
    assert @booking.accepted?, booking.inspect
    sign_in @ana
    get host_bookings_path

    snapshot = css_select("template[data-timed-key='#{@booking.id}'][data-timed-delay='10000']").sole
    token = snapshot["data-timed-token"]
    assert_raises(TIMED::Invalid) { TIMED.cancel!(@ana, token) }
    assert @booking.reload.accepted?

    travel 10.seconds
    assert_difference "Notification.count", 1 do
      post_background(token: token)
    end
    assert @booking.reload.cancelled?
    assert Notification.exists?(recipient: @ana, actor: @diego, notifiable: @booking,
                                event_key: "booking_cancelled_by_cleaner")
    assert_select "turbo-stream[action=replace][target=?]", "notifications_bell_user_#{@ana.id}"
    assert_select "[data-replacement-message]", count: 0

    calls = stub_recommendation { [503, ""] }
    assert_no_difference %w[Booking.count Notification.count] do
      post_background
      assert_select "turbo-stream[action=update][target$='-proactive'] [data-replacement-message=?]", @booking.id.to_s
      post_background(conversation: "b" * 24)
      assert_select "[data-replacement-message=?]", @booking.id.to_s
      post_background(token: token)
    end
    assert_equal 1, calls.size
  end

  test "only the verified host can fire the timer and explicitly rearming preserves cancelled history" do
    capture_io { @booking = TIMED.arm!(delay: 2) }
    token = TIMED.dashboard(@ana).fetch(:token)
    outsider = create_user(:host, "timer-outsider@example.test")

    travel 3.seconds
    assert_nil TIMED.dashboard(outsider)
    assert_raises(TIMED::Invalid) { TIMED.cancel!(outsider, token) }
    assert @booking.reload.accepted?

    assert TIMED.cancel!(@ana, token)
    assert_raises(TIMED::Invalid) { TIMED.arm!(delay: 2) }
    capture_io { @rearmed = TIMED.arm!(delay: 2, rearm: true) }
    assert @booking.reload.cancelled?
    assert @rearmed.accepted?
    assert_no_difference "Booking.count" do
      assert_equal @rearmed, TIMED.arm!(delay: 2, rearm: true)
    end
    next_token = TIMED.dashboard(@ana).fetch(:token)
    travel 3.seconds
    assert TIMED.cancel!(@ana, next_token)
    briefing = AssistantBriefing.new(@ana)
    assert_equal([@rearmed.id], briefing.replacement_targets(excluding: []).map { |target| target.cancellation.id })
    assert_empty briefing.replacement_targets(excluding: [@rearmed.id])
  end

  test "arming and rearming clear only the stale fixture alerts before the timer creates a fresh one" do
    capture_io { DemoCalendarDataset::Replacement.correct_existing! }
    original = @property.bookings.cancelled.sole
    unrelated_property = create_property(@ana, neighborhood: "Lapa")
    unrelated = unrelated_property.bookings.create!(cleaner: @diego, starts_at: START, ends_at: START + 2.hours,
                                                    status: :accepted)
    unrelated.cancel!(actor: @diego)
    other_event = Notification.notify!(recipient: @ana, actor: @diego, notifiable: original,
                                       event_key: "booking_accepted")
    cancellations = @ana.notifications.where(event_key: "booking_cancelled_by_cleaner")
    unrelated_alert = cancellations.find_by!(notifiable: unrelated)
    assert_equal original, cancellations.where.not(id: unrelated_alert.id).sole.notifiable

    capture_io { @booking = TIMED.arm!(delay: 2) }
    assert_equal [unrelated_alert.id], cancellations.ids
    token = TIMED.dashboard(@ana).fetch(:token)
    travel 3.seconds
    assert TIMED.cancel!(@ana, token)
    previous_alert = cancellations.where.not(id: unrelated_alert.id).sole
    assert_equal @booking, previous_alert.notifiable

    capture_io { @rearmed = TIMED.arm!(delay: 2, rearm: true) }
    assert_equal [unrelated_alert.id], cancellations.ids
    assert other_event.reload.unread?
    assert unrelated_alert.reload.unread?
    assert original.reload.cancelled?
    assert @booking.reload.cancelled?

    token = TIMED.dashboard(@ana).fetch(:token)
    travel 3.seconds
    assert_difference -> { cancellations.unread.count }, 1 do
      assert TIMED.cancel!(@ana, token)
      assert_equal false, TIMED.cancel!(@ana, token)
    end
    fresh_alert = cancellations.where.not(id: unrelated_alert.id).sole
    assert_equal @rearmed, fresh_alert.notifiable
    assert_equal Time.current, fresh_alert.created_at
    assert_operator fresh_alert.created_at, :>, previous_alert.created_at
  end

  test "arming accounts for the configured delay and a valid timer cannot bypass the cleaner cutoff" do
    travel_to ScheduleClock.instant(START - 5.minutes - 9.seconds)
    assert_no_difference "Booking.count" do
      assert_raises(DemoCalendarDataset::Conflict) { capture_io { TIMED.arm!(delay: 10) } }
    end

    travel_to ScheduleClock.instant(START - 5.minutes - 11.seconds)
    capture_io { @booking = TIMED.arm!(delay: 10) }
    token = TIMED.dashboard(@ana).fetch(:token)
    travel 12.seconds

    assert_raises(Booking::InvalidTransition) { TIMED.cancel!(@ana, token) }
    assert @booking.reload.accepted?
    assert_nil TIMED.dashboard(@ana)
  end

  private

  def post_background(token: nil, conversation: CONVERSATION)
    params = { proactive: "1", conversation_token: conversation, timed_cancellation: token }
    post assistant_path, params: { assistant: params }, as: :turbo_stream
    assert_response :success
  end
end
