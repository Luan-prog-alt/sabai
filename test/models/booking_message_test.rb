require "test_helper"
require_relative "../support/booking_test_helpers"

class BookingMessageTest < ActiveSupport::TestCase
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "chat-host@example.test")
    @cleaner = create_user(:cleaner, "chat-cleaner@example.test", price_per_cleaning: 100)
    (0..6).each { |wday| create_availability(@cleaner, wday) }
    @property = create_property(@host)
    starts_at = 3.days.from_now.change(hour: 10, min: 0)
    @booking = request_booking(host: @host, cleaner: @cleaner, property: @property,
                               starts_at: starts_at, ends_at: starts_at + 2.hours)
  end

  test "host and cleaner of the booking can write while the request is pending" do
    assert @booking.messages.create(sender: @host, body: "  Hello there  ").persisted?
    assert @booking.messages.create(sender: @cleaner, body: "Hi!").persisted?
    assert_equal ["Hello there", "Hi!"], @booking.messages.chronological.pluck(:body)
  end

  test "nobody outside the booking can write, not even another host, cleaner or an admin" do
    outsiders = [create_user(:host, "other-host@example.test"), create_user(:cleaner, "other-cleaner@example.test"),
                 create_user(:admin, "chat-admin@example.test")]

    outsiders.each do |outsider|
      message = @booking.messages.build(sender: outsider, body: "Let me in")

      assert_not message.save, outsider.role
      assert_includes message.errors[:base], "Only the host and the cleaner of this cleaning can write here."
    end
  end

  test "blocks contact details and says which kind" do
    message = @booking.messages.build(sender: @host, body: "Call me on 21 99999-8888")

    assert_not message.save
    assert_equal ["Messages can't include phone numbers. Keep the conversation on Sabai."], message.errors[:base]
  end

  test "rejects blank and oversized messages" do
    assert_not @booking.messages.build(sender: @host, body: "   ").save
    assert_not @booking.messages.build(sender: @host, body: "a" * (BookingMessage::MAX_LENGTH + 1)).save
    assert @booking.messages.build(sender: @host, body: "a" * BookingMessage::MAX_LENGTH).save
  end

  test "the conversation stays open while the cleaning is accepted or in progress" do
    @booking.accept!
    assert @booking.chat_open?
    start_on_scheduled_day(@booking)
    assert @booking.chat_open?
  end

  test "the conversation is archived when the cleaning is declined, cancelled or completed" do
    @booking.messages.create!(sender: @host, body: "Before the end")

    { "declined" => -> { @booking.decline! }, "cancelled" => -> { @booking.cancel! } }.each do |status, finish|
      Booking.transaction(requires_new: true) do
        finish.call
        assert_archived status
        raise ActiveRecord::Rollback
      end
      @booking.reload
    end

    @booking.accept!
    travel_to(@booking.starts_at) do
      @booking.start!
      @booking.tasks.each(&:complete!)
      @booking.complete!
    end
    assert_archived "completed"
  end

  test "a new cleaning starts with an empty conversation" do
    @booking.messages.create!(sender: @host, body: "About the first cleaning")
    later = @booking.starts_at + 1.day
    second = request_booking(host: @host, cleaner: @cleaner, property: @property, starts_at: later, ends_at: later + 2.hours)

    assert_empty second.messages
    assert_equal 1, @booking.messages.count
  end

  test "the text stays out of inspect and of the SQL log" do
    message = @booking.messages.create!(sender: @host, body: "Private words")

    assert_not_includes message.inspect, "Private words"
    assert_equal "[FILTERED]", BookingMessage.inspection_filter.filter_param("body", "Private words")
  end

  test "a message written while the cleaning ends in another request is refused" do
    stale = Booking.find(@booking.id)
    @booking.decline!

    message = stale.messages.build(sender: @host, body: "Too late")

    assert_not message.save
    assert_includes message.errors[:base], "This conversation is archived."
  end

  test "recent keeps the newest messages in chronological order" do
    first = @booking.messages.create!(sender: @host, body: "one", created_at: 3.minutes.ago)
    second = @booking.messages.create!(sender: @cleaner, body: "two", created_at: 2.minutes.ago)

    assert_equal [first, second], @booking.messages.recent.to_a
  end

  private

  def assert_archived(status)
    assert_equal status, @booking.status
    assert_not @booking.chat_open?
    message = @booking.messages.build(sender: @host, body: "After the end")
    assert_not message.save, status
    assert_includes message.errors[:base], "This conversation is archived."
    assert_equal 1, @booking.messages.count
  end
end
