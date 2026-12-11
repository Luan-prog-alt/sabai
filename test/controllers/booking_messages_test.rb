require "test_helper"
require_relative "../support/booking_test_helpers"

# A conversa de um booking nunca aparece nem aceita escrita de quem não participa dele.
class BookingMessagesTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  SECRET = "Balcony plants need water".freeze

  setup do
    @host = create_user(:host, "talk-host@example.test", name: "Helena Host")
    @cleaner = create_user(:cleaner, "talk-cleaner@example.test", name: "Caio Cleaner", price_per_cleaning: 100)
    @other_host = create_user(:host, "nosy-host@example.test", name: "Nora Host")
    @other_cleaner = create_user(:cleaner, "nosy-cleaner@example.test", name: "Nico Cleaner", price_per_cleaning: 90)
    @admin = create_user(:admin, "talk-admin@example.test", name: "Ada Admin")
    [@cleaner, @other_cleaner].each { |cleaner| (0..6).each { |wday| create_availability(cleaner, wday) } }
    @property = create_property(@host, name: "Talk Loft")
    @starts_at = 3.days.from_now.change(hour: 10, min: 0)
    @booking = request_booking(host: @host, cleaner: @cleaner, property: @property,
                               starts_at: @starts_at, ends_at: @starts_at + 2.hours)
    @booking.messages.create!(sender: @host, body: SECRET)
  end

  test "host and cleaner read and answer the conversation on their booking pages" do
    sign_in @cleaner
    get cleaner_booking_path(@booking)
    assert_select "#messages .sabai-message", text: /Helena Host.*#{SECRET}/m
    assert_select "form[action='#{booking_messages_path(@booking)}'] textarea[name='message[body]']"

    post booking_messages_path(@booking), params: { message: { body: "I will water them." } }
    assert_redirected_to cleaner_booking_path(@booking, anchor: "messages")

    sign_out @cleaner
    sign_in @host
    get host_booking_path(@booking)
    assert_select "#messages .sabai-message", text: /Caio Cleaner.*I will water them\./m
    assert_select "#messages .sabai-message-own", text: /You.*#{SECRET}/m

    post booking_messages_path(@booking), params: { message: { body: "Thank you!" } }
    assert_redirected_to host_booking_path(@booking, anchor: "messages")
    assert_equal [@host.id, @cleaner.id, @host.id], @booking.messages.chronological.pluck(:sender_id)
  end

  test "another host and another cleaner get not found and cannot write" do
    [@other_host, @other_cleaner].each do |outsider|
      sign_in outsider

      assert_no_difference -> { BookingMessage.count } do
        post booking_messages_path(@booking), params: { message: { body: "Hello from outside" } }
      end
      assert_response :not_found, outsider.email

      # Um 404 não grava a sessão do teste: entra de novo antes do próximo pedido.
      sign_in outsider
      get outsider.host? ? host_booking_path(@booking) : cleaner_booking_path(@booking)
      assert_response :not_found, outsider.email
      assert_not_includes response.body, SECRET
      sign_out outsider
    end
  end

  test "the conversation of one booking never shows on another booking of the same people" do
    other_property = create_property(@other_host, name: "Nora Flat")
    later = @starts_at + 1.day
    other_booking = request_booking(host: @other_host, cleaner: @cleaner, property: other_property,
                                    starts_at: later, ends_at: later + 2.hours)
    other_booking.messages.create!(sender: @other_host, body: "Nora private note")

    sign_in @cleaner
    get cleaner_booking_path(@booking)
    assert_not_includes response.body, "Nora private note"
    get cleaner_booking_path(other_booking)
    assert_not_includes response.body, SECRET

    sign_out @cleaner
    sign_in @host
    get host_bookings_path
    assert_not_includes response.body, "Nora private note"
  end

  test "a visitor is sent to sign in" do
    assert_no_difference -> { BookingMessage.count } do
      post booking_messages_path(@booking), params: { message: { body: "Hello" } }
    end
    assert_redirected_to new_user_session_path
  end

  test "the admin reads the conversation but cannot write" do
    sign_in @admin
    get admin_booking_path(@booking)
    assert_response :success
    assert_select "#messages .sabai-message", text: /Helena Host.*#{SECRET}/m
    assert_select "#messages form", count: 0

    assert_no_difference -> { BookingMessage.count } do
      post booking_messages_path(@booking), params: { message: { body: "Admin speaking" } }
    end
    assert_redirected_to root_path
  end

  test "a message with contact details is refused with the reason" do
    sign_in @cleaner

    ["Call 21 99999-8888", "Write to caio@example.test", "See www.example.test", "Rua das Flores, 120",
     "Add me on WhatsApp"].each do |body|
      assert_no_difference -> { BookingMessage.count }, body do
        post booking_messages_path(@booking), params: { message: { body: body } }
      end
      assert_redirected_to cleaner_booking_path(@booking, anchor: "messages")
      assert_match(/Messages can't include .+\. Keep the conversation on Sabai\./, flash[:alert])
    end
  end

  test "a finished cleaning keeps the history read only for both" do
    @booking.decline!

    { @host => host_booking_path(@booking), @cleaner => cleaner_booking_path(@booking) }.each do |user, path|
      sign_in user
      get path
      assert_select "#messages .sabai-message", text: /#{SECRET}/
      assert_select "#messages form", count: 0
      assert_select "#messages [role=status]", text: /archived/

      assert_no_difference -> { BookingMessage.count } do
        post booking_messages_path(@booking), params: { message: { body: "One more thing" } }
      end
      assert_redirected_to "#{path}#messages"
      assert_equal "This conversation is archived.", flash[:alert]
      sign_out user
    end
  end

  test "message text is rendered as text, never as markup" do
    @booking.messages.create!(sender: @host, body: "<script>alert(1)</script> <b>bold</b>")
    sign_in @cleaner
    get cleaner_booking_path(@booking)

    assert_not_includes response.body, "<script>alert(1)</script>"
    assert_includes response.body, "&lt;script&gt;alert(1)&lt;/script&gt;"
  end

  test "the host no longer sees the cleaner's e-mail" do
    sign_in @host
    get host_booking_path(@booking)
    assert_not_includes response.body, @cleaner.email
    assert_select ".sabai-booking-facts dd", text: "Caio Cleaner"

    get new_host_property_booking_path(@property), params: { starts_at: (@starts_at + 2.days).iso8601,
                                                             ends_at: (@starts_at + 2.days + 2.hours).iso8601 }
    assert_includes response.body, "Caio Cleaner"
    assert_not_includes response.body, @cleaner.email
    assert_not_includes response.body, @other_cleaner.email
  end

  test "message text is filtered from the logs" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    assert_equal "[FILTERED]", filter.filter(message: { body: SECRET })[:message][:body]
  end

  test "sender, booking and time come from the server, never from the form" do
    other_property = create_property(@other_host, name: "Nora Flat")
    later = @starts_at + 1.day
    other_booking = request_booking(host: @other_host, cleaner: @cleaner, property: other_property,
                                    starts_at: later, ends_at: later + 2.hours)
    sign_in @cleaner

    assert_difference -> { @booking.messages.count }, 1 do
      post booking_messages_path(@booking), params: {
        message: { body: "Forged fields", sender_id: @host.id, booking_id: other_booking.id,
                   created_at: 1.year.ago.iso8601 }
      }
    end

    message = BookingMessage.order(:id).last
    assert_equal [@cleaner.id, @booking.id], [message.sender_id, message.booking_id]
    assert_operator message.created_at, :>, 1.minute.ago
    assert_empty other_booking.messages
  end

  test "a request without the message is a bad request" do
    sign_in @cleaner
    post booking_messages_path(@booking), params: { body: "loose" }
    assert_response :bad_request
  end

  test "sending a message asks only the two participants to refresh, without the text" do
    [@host, @cleaner].each do |user|
      payloads = capture_broadcasts(stream_for(user)) do
        @booking.messages.create!(sender: @cleaner, body: "Refresh please")
      end

      assert_equal 1, payloads.size, user.email
      assert_includes payloads.first, 'action="refresh"'
      assert_not_includes payloads.first, "Refresh please"
    end

    [@other_host, @other_cleaner, @admin].each do |user|
      assert_no_broadcasts(stream_for(user)) { @booking.messages.create!(sender: @cleaner, body: "Refresh again") }
    end
  end

  test "only pages that can write subscribe to the conversation stream" do
    sign_in @host
    get host_booking_path(@booking)
    assert_select "turbo-cable-stream-source[channel=BookingMessagesChannel]", count: 1

    sign_out @host
    sign_in @admin
    get admin_booking_path(@booking)
    assert_select "turbo-cable-stream-source", count: 0
  end

  private

  def stream_for(user)
    Turbo::StreamsChannel.send(:stream_name_from, [user, @booking, :messages])
  end
end
