require "test_helper"
require_relative "../support/booking_test_helpers"

class BookingMessagesChannelTest < ActionCable::Channel::TestCase
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "chat-stream-host@example.test")
    @cleaner = create_user(:cleaner, "chat-stream-cleaner@example.test", price_per_cleaning: 100)
    (0..6).each { |wday| create_availability(@cleaner, wday) }
    starts_at = 3.days.from_now.change(hour: 10, min: 0)
    @booking = request_booking(host: @host, cleaner: @cleaner, property: create_property(@host),
                               starts_at: starts_at, ends_at: starts_at + 2.hours)
  end

  test "a participant subscribes to their own stream of the conversation" do
    stub_connection current_user: @host
    signed = BookingMessagesChannel.signed_stream_name([@host, @booking, :messages])

    subscribe signed_stream_name: signed

    assert subscription.confirmed?
    assert_has_stream BookingMessagesChannel.verified_stream_name(signed)
  end

  test "nobody subscribes to another person's stream, even with a valid signature" do
    stolen = BookingMessagesChannel.signed_stream_name([@host, @booking, :messages])

    [@cleaner, create_user(:host, "chat-stream-other@example.test")].each do |user|
      stub_connection current_user: user
      subscribe signed_stream_name: stolen

      assert subscription.rejected?, user.email
      assert_no_streams
    end
  end

  test "a forged or unrelated stream name is rejected" do
    stub_connection current_user: @host

    ["not-signed", BookingMessagesChannel.signed_stream_name([@host, :booking_lifecycle])].each do |name|
      subscribe signed_stream_name: name

      assert subscription.rejected?, name
    end
  end
end
