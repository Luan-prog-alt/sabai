require "test_helper"
require_relative "../support/booking_test_helpers"
require_relative "../support/embedding_test_helpers"

class AssistantReplacementsTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers
  include EmbeddingTestHelpers

  CONVERSATION = "a" * 24
  TURBO = { "Accept" => "text/vnd.turbo-stream.html" }.freeze

  setup do
    travel_to Time.utc(2027, 2, 1, 10)
    @checkout = ScheduleClock.today.tomorrow.in_time_zone.change(hour: 11)
    @host = create_user(:host, "replacement-host@example.test")
    @property = create_property(@host, name: "Garden Loft", neighborhood: "Lapa")
    place(@property, -22.914, -43.184)
    @replacement = cleaner("Nearby Cleaner", "Lapa", -22.915, -43.184)
    @farther = cleaner("Farther Cleaner", "Lapa", -22.935, -43.19)
    cleaner("Outside Cleaner", "Ipanema", -22.914, -43.184)
    original = cleaner("Original Cleaner", "Lapa", -22.914, -43.184)
    @property.reservations.create!(check_in_at: @checkout - 2.days, check_out_at: @checkout)
    @arrival = @property.reservations.create!(check_in_at: @checkout + 4.hours, check_out_at: @checkout + 3.days)
    cancelled = request_booking(host: @host, cleaner: original, property: @property,
                                starts_at: @checkout, ends_at: @checkout + 2.hours)
    cancelled.accept!(notify: false)
    cancelled.cancel!(actor: original)
    stub_recommendation { [503, ""] }
    sign_in @host
  end

  test "explicit confirmation requests the nearby replacement who can accept before the imminent start" do
    travel_to ScheduleClock.instant(@checkout - 2.minutes)
    assert_no_difference "Booking.count" do
      ask("Encontre um substituto para a limpeza cancelada")
    end
    assert_includes response.body, "Garden Loft"
    assert_includes response.body, "Nearby Cleaner"
    assert_includes response.body, "Posso enviar uma solicitação para este profissional?"
    assert_select "button[name='assistant[decision]'][value=yes]", text: "Sim"
    assert_select "button[name='assistant[decision]'][value=no]", text: "Não"

    nonce = offer_nonce
    assert_difference({ "Booking.count" => 1, "Notification.count" => 1 }) { decide(nonce, "yes") }
    request = @property.bookings.pending.sole
    assert_equal @replacement, request.cleaner
    assert_equal [@checkout, @checkout + 2.hours], [request.starts_at, request.ends_at]
    assert Notification.exists?(recipient: @replacement, actor: @host, notifiable: request,
                                event_key: "booking_requested")
    assert_includes response.body, "aguardando o aceite"

    assert_no_difference %w[Booking.count Notification.count] do
      decide(nonce, "yes")
      ask("Encontre um substituto para a limpeza cancelada")
    end
    assert_select "button[name='assistant[decision]']", count: 0

    travel_to ScheduleClock.instant(@checkout - 1.minute)
    sign_in @replacement
    patch accept_cleaner_booking_path(request)
    assert_redirected_to cleaner_booking_path(request)
    assert request.reload.accepted?
  end

  test "replacement confirmation at the scheduled start cannot create a request" do
    travel_to ScheduleClock.instant(@checkout - 1.minute)
    ask("Find a replacement for the cancelled cleaning")
    nonce = offer_nonce

    travel_to ScheduleClock.instant(@checkout)
    assert_no_difference(%w[Booking.count Notification.count]) { decide(nonce, "yes") }
    assert_includes response.body, "offer has expired or the schedule changed"
  end

  test "declining a floating conversation offer prevents it from being reused" do
    ask("Find a replacement for my cancelled cleaning", headers: TURBO)
    assert_select "turbo-stream[action=append] button[value=yes]", text: "Yes"
    nonce = offer_nonce

    assert_no_difference %w[Booking.count Notification.count] do
      decide(nonce, "no", headers: TURBO)
      assert_includes response.body, "didn’t send a request"
      decide(nonce, "yes", headers: TURBO)
      assert_includes response.body, "offer has expired or the schedule changed"
    end
  end

  test "rechecks availability and rejects the stale candidate even if another cleaner is free" do
    ask("Find a replacement for the cancelled cleaning")
    nonce = offer_nonce
    @replacement.availabilities.find_by!(wday: @checkout.wday).destroy!

    assert_no_difference %w[Booking.count Notification.count] do
      decide(nonce, "yes")
    end
    assert_includes response.body, "offer has expired or the schedule changed"
  end

  test "rechecks ownership at confirmation" do
    ask("Find a replacement for the cancelled cleaning")
    nonce = offer_nonce
    @property.update!(user: create_user(:host, "replacement-other-host@example.test"))

    assert_no_difference %w[Booking.count Notification.count] do
      decide(nonce, "yes")
    end
    assert_includes response.body, "offer has expired or the schedule changed"
  end

  test "an unsafe turnover explains the shortage and suggests a safe check-in without an offer" do
    @arrival.update!(check_in_at: @checkout + 90.minutes)

    assert_no_difference %w[Booking.count Reservation.count] do
      ask("Find a replacement for the cancelled cleaning")
    end

    assert_includes response.body, "short by 1h"
    assert_includes response.body, "13:30"
    assert_select "button[name='assistant[decision]']", count: 0
  end

  test "a changed guest window invalidates a prior confirmation" do
    ask("Find a replacement for the cancelled cleaning")
    nonce = offer_nonce
    @arrival.update!(check_in_at: @checkout + 90.minutes)

    assert_no_difference %w[Booking.count Notification.count] do
      decide(nonce, "yes")
    end
    assert_includes response.body, "offer has expired or the schedule changed"
  end

  test "an explicit date cannot offer a different day's cancellation" do
    ask("Find a replacement for the cancelled cleaning on #{(@checkout.to_date + 1).iso8601}")
    assert_includes response.body, "no upcoming cancelled cleaning"
    assert_select "button[name='assistant[decision]']", count: 0
  end

  test "opening the standalone assistant offers a replacement with an authorized profile link" do
    travel_to ScheduleClock.instant(@checkout - 8.days) do
      past = @property.bookings.create!(cleaner: @replacement, starts_at: @checkout - 7.days,
                                        ends_at: @checkout - 7.days + 2.hours, status: :completed)
      past.create_review!(rating: 5, comment: "Careful work on the last turnover.")
    end

    assert_no_difference "Booking.count" do
      get assistant_path
      assert_response :success
    end
    assert_includes response.body, "Original Cleaner"
    assert_includes response.body, "11:00–13:00"
    offer = css_select("form[id^='assistant-replacement-']").sole
    token = offer.at_css("input[name='assistant[conversation_token]']")["value"]
    nonce = offer_nonce
    profile = css_select(".sabai-assistant-answer a[target='_blank']").sole
    assert_equal "Nearby Cleaner", profile.text.strip
    path = profile["href"]
    assert_equal host_property_cleaner_profile_path(@property, @replacement), path

    get path
    assert_response :success
    assert_select ".cleaner-profile-reviews", text: /Careful work on the last turnover/
    assert_select "a[href=?]", edit_cleaner_profile_path, count: 0
    assert_select ".cleaner-profile-page #availability", count: 0

    get new_host_property_booking_path(@property),
        params: { starts_at: @checkout.strftime("%FT%R"), ends_at: (@checkout + 2.hours).strftime("%FT%R") }
    assert_response :success
    assert_select ".sabai-cleaner-card a[href=?][target='_blank']", path, text: "View profile"
    assert_select ".sabai-cleaner-card details", count: 0
    assert_select ".sabai-cleaner-card input[name='booking[cleaner_id]'][value=?]", @replacement.id.to_s

    assert_difference({ "Booking.count" => 1, "Notification.count" => 1 }) do
      post assistant_path, params: { assistant: { decision: "yes", offer_nonce: nonce, conversation_token: token } },
                           headers: { "Turbo-Frame" => "assistant-conversation" }, as: :turbo_stream
    end
    assert_response :success
    assert_select "turbo-frame#assistant-conversation #assistant_answer", text: /awaiting the cleaner/
    assert @property.bookings.pending.exists?(cleaner: @replacement)

    sign_in create_user(:host, "replacement-viewer@example.test")
    get path
    assert_response :not_found
  end

  test "the floating briefing offers a cancellation once and does not repeat a dismissal" do
    get host_bookings_path
    assert_select "template[data-replacement]:not([data-replacement=''])[data-count]", count: 1
    assert_select "[data-assistant-panel-target='proactive'] + [data-assistant-panel-target='briefing']"

    assert_no_difference %w[Booking.count Notification.count] do
      open_proactively
      nonce = offer_nonce
      assert_select "turbo-stream[action=update][target$='-proactive'] .sabai-assistant-answer > div" do
        assert_select "h2", text: "Replace a cancelled cleaning"
        assert_select "button[value=yes]"
      end
      open_proactively
      assert_select "input[name='assistant[offer_nonce]']", count: 0
      decide(nonce, "no", headers: TURBO)
      assert_select "turbo-stream[action=remove][target=?]", "assistant-replacement-#{nonce}"
      open_proactively
      assert_select "input[name='assistant[offer_nonce]']", count: 0
    end
  end

  test "the proactive briefing skips an already covered cancellation" do
    request_booking(host: @host, cleaner: @replacement, property: @property,
                    starts_at: @checkout, ends_at: @checkout + 2.hours).accept!(notify: false)

    open_proactively
    assert_select "input[name='assistant[offer_nonce]']", count: 0
    refute_includes response.body, "Original Cleaner"
  end

  test "refreshing restores an unanswered proactive offer and an explicit dismissal survives another refresh" do
    assert_no_difference %w[Booking.count Notification.count] do
      open_proactively
      original_nonce = offer_nonce

      refreshed_token = "b" * 24
      open_proactively(token: refreshed_token)
      assert_select "turbo-stream[action=update][target$='-proactive'] .sabai-assistant-answer > div" do
        assert_select "button[value=yes]"
        assert_select "button[value=no]"
      end
      refute_equal original_nonce, offer_nonce

      decide(offer_nonce, "no", headers: TURBO, token: refreshed_token)
      open_proactively(token: "c" * 24)
      assert_select "input[name='assistant[offer_nonce]']", count: 0
    end
  end

  test "a previously seen cancellation with an unanswered proactive offer can be shown again" do
    booking_id = @property.bookings.cancelled.sole.id
    identity = "previous-host-session"
    session = {
      AssistantConversation::REPLACEMENTS_KEY => { "identity" => identity, "ids" => [booking_id, booking_id + 1] },
      AssistantConversation::KEY => {
        "floating:#{CONVERSATION}" => {
          "identity" => identity, "at" => Time.current.to_i,
          "selection" => { "replacement_offer" => { "booking_id" => booking_id, "proactive" => true } }
        }
      }
    }
    conversation = AssistantConversation.new(session, identity: identity, surface: "floating", token: "b" * 24)

    assert_equal [booking_id + 1], conversation.seen_replacements
  end

  test "the proactive briefing shows when no compatible replacement is available" do
    @replacement.update!(active: false)
    @farther.update!(active: false)
    open_proactively
    assert_includes response.body, "No cleaner serving this area is available"
    assert_select "input[name='assistant[offer_nonce]']", count: 0
    open_proactively
    refute_includes response.body, "No cleaner serving this area is available"
  end

  private

  def cleaner(name, neighborhoods, lat, lng)
    create_user(:cleaner, "#{name.parameterize}@example.test", name: name, neighborhoods: neighborhoods).tap do |user|
      create_availability(user, @checkout.wday)
      place(user, lat, lng)
    end
  end

  def place(record, lat, lng)
    record.update!(area_latitude: lat, area_longitude: lng, area_coordinate_source: AreaLocated::DEMO_SOURCE)
  end

  def ask(question, headers: {})
    post assistant_path, params: { assistant: { question: question, conversation_token: CONVERSATION } },
                         headers: headers
    assert_response :success
  end

  def open_proactively(token: CONVERSATION)
    post assistant_path, params: { assistant: { proactive: "1", conversation_token: token } }, headers: TURBO
    assert_response :success
  end

  def offer_nonce
    assert_select("input[name='assistant[offer_nonce]']", count: 1).first["value"]
  end

  def decide(nonce, decision, headers: {}, token: CONVERSATION)
    params = { offer_nonce: nonce, decision: decision, conversation_token: token }
    post assistant_path, params: { assistant: params }, headers: headers
    assert_response :success
  end
end
