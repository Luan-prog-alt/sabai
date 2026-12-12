require "test_helper"
require_relative "../support/booking_test_helpers"

class AssistantPolicyTest < ActiveSupport::TestCase
  include BookingTestHelpers

  test "hosts and cleaners use the assistant, admins do not" do
    assert AssistantPolicy.new(create_user(:host, "assistant-host@example.test"), :assistant).show?
    assert AssistantPolicy.new(create_user(:cleaner, "assistant-cleaner@example.test"), :assistant).show?
    assert_not AssistantPolicy.new(create_user(:admin, "assistant-admin@example.test"), :assistant).show?
  end
end
