require "test_helper"
require_relative "../support/booking_test_helpers"

class SupportTicketTest < ActiveSupport::TestCase
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "ticket-host@example.test")
    @cleaner = create_user(:cleaner, "ticket-cleaner@example.test", price_per_cleaning: 100)
    @admin = create_user(:admin, "ticket-admin@example.test")
  end

  test "opens a ticket together with its first message" do
    ticket = open_ticket(@host)

    assert ticket.persisted?
    assert ticket.open?
    assert_equal ["The page stays blank."], ticket.messages.map(&:body)
    assert_equal @host, ticket.messages.first.author
  end

  test "nothing is saved when the description is missing or the category is unknown" do
    assert_no_difference [-> { SupportTicket.count }, -> { SupportTicketMessage.count }] do
      assert_not open_ticket(@host, body: "  ").persisted?
      assert_not open_ticket(@host, category: "gossip").persisted?
      assert_not open_ticket(@host, subject: "").persisted?
    end
  end

  test "admins do not open tickets" do
    assert_not open_ticket(@admin).persisted?
  end

  test "a ticket can only cite a cleaning of the person who opens it" do
    (0..6).each { |wday| create_availability(@cleaner, wday) }
    starts_at = 3.days.from_now.change(hour: 10, min: 0)
    booking = request_booking(host: @host, cleaner: @cleaner, property: create_property(@host),
                              starts_at: starts_at, ends_at: starts_at + 2.hours)
    stranger = create_user(:host, "ticket-stranger@example.test")

    assert open_ticket(@host, booking: booking).persisted?
    assert open_ticket(@cleaner, booking: booking).persisted?
    assert_not open_ticket(stranger, booking: booking).persisted?
  end

  test "an answer from the team marks it answered and a new message from the owner reopens it" do
    ticket = open_ticket(@host)

    ticket.reply!(author: @admin, body: "Try reloading the page.")
    assert ticket.reload.answered?

    ticket.reply!(author: @host, body: "Still blank.")
    assert ticket.reload.open?
    assert_equal 3, ticket.messages.count
  end

  test "only the owner and the team write on a ticket" do
    ticket = open_ticket(@host)

    [@cleaner, create_user(:host, "ticket-other@example.test")].each do |outsider|
      assert_raises(ActiveRecord::RecordInvalid) { ticket.reply!(author: outsider, body: "Me too") }
    end
    assert_equal 1, ticket.messages.count
    assert ticket.reload.open?
  end

  test "a closed ticket takes no more messages" do
    ticket = open_ticket(@host)
    ticket.close!

    assert ticket.reload.closed?
    assert_raises(SupportTicket::Closed) { ticket.reply!(author: @host, body: "One more thing") }
    assert_raises(SupportTicket::Closed) { SupportTicket.find(ticket.id).reply!(author: @admin, body: "Late answer") }
    assert_equal 1, ticket.messages.count
  end

  test "the text stays out of inspect" do
    message = open_ticket(@host).messages.first

    assert_not_includes message.inspect, "The page stays blank."
  end

  private

  def open_ticket(user, category: "failure", subject: "Blank page", body: "The page stays blank.", booking: nil)
    SupportTicket.open_for(user, category: category, subject: subject, body: body, booking: booking)
  end
end
