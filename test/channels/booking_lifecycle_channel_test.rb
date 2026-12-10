require "test_helper"
require_relative "../support/booking_test_helpers"

class BookingLifecycleChannelTest < ActionCable::Channel::TestCase
  include BookingTestHelpers

  test "subscribes a participant to their own signed stream" do
    host = create_user(:host, "stream-host@example.test")
    stub_connection current_user: host
    signed_stream_name = BookingLifecycleChannel.signed_stream_name([host, :booking_lifecycle])

    subscribe signed_stream_name: signed_stream_name

    assert subscription.confirmed?
    assert_has_stream BookingLifecycleChannel.verified_stream_name(signed_stream_name)
  end

  test "rejects another participant's signed stream even with a valid signature" do
    host = create_user(:host, "another-stream-host@example.test")
    cleaner = create_user(:cleaner, "stream-cleaner@example.test")
    stub_connection current_user: cleaner

    subscribe signed_stream_name: BookingLifecycleChannel.signed_stream_name([host, :booking_lifecycle])

    assert subscription.rejected?
    assert_no_streams
  end
end
