require "test_helper"
require_relative "../support/booking_test_helpers"

# A policy é a segunda barreira: mesmo que alguém carregue o ticket fora do escopo, ela recusa.
class SupportTicketPolicyTest < ActiveSupport::TestCase
  include BookingTestHelpers

  setup do
    @owner = create_user(:host, "policy-owner@example.test")
    @stranger = create_user(:host, "policy-stranger@example.test")
    @cleaner = create_user(:cleaner, "policy-cleaner@example.test")
    @admin = create_user(:admin, "policy-admin@example.test")
    @ticket = SupportTicket.open_for(@owner, category: "question", subject: "Mine", body: "Only mine")
  end

  test "only the owner and the admins may read, answer and close a ticket" do
    %i[show? reply? close?].each do |action|
      assert SupportTicketPolicy.new(@owner, @ticket).public_send(action), action
      assert SupportTicketPolicy.new(@admin, @ticket).public_send(action), action
      assert_not SupportTicketPolicy.new(@stranger, @ticket).public_send(action), action
      assert_not SupportTicketPolicy.new(@cleaner, @ticket).public_send(action), action
    end
  end

  test "hosts and cleaners open tickets, admins do not" do
    assert SupportTicketPolicy.new(@owner, SupportTicket).create?
    assert SupportTicketPolicy.new(@cleaner, SupportTicket).create?
    assert_not SupportTicketPolicy.new(@admin, SupportTicket).create?
  end

  test "the scope gives each person their own tickets and the admin all of them" do
    other = SupportTicket.open_for(@cleaner, category: "suggestion", subject: "Theirs", body: "Not yours")

    assert_equal [@ticket], SupportTicketPolicy::Scope.new(@owner, SupportTicket).resolve.to_a
    assert_equal [other], SupportTicketPolicy::Scope.new(@cleaner, SupportTicket).resolve.to_a
    assert_empty SupportTicketPolicy::Scope.new(@stranger, SupportTicket).resolve
    assert_equal [@ticket, other].sort_by(&:id), SupportTicketPolicy::Scope.new(@admin, SupportTicket).resolve.order(:id).to_a
  end
end
