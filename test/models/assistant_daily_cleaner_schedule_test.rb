require "test_helper"
require_relative "../support/booking_test_helpers"
require_relative "../support/embedding_test_helpers"

class AssistantDailyCleanerScheduleTest < ActiveSupport::TestCase
  include BookingTestHelpers
  include EmbeddingTestHelpers

  setup do
    @original_zone = Rails.configuration.x.schedule_time_zone
    Rails.configuration.x.schedule_time_zone = "Brasilia"
    travel_to Time.utc(2026, 12, 18, 1, 30)
    @day = Date.new(2026, 12, 18)
    @host = create_user(:host, "daily-host@example.test")
    @cleaner = create_user(:cleaner, "daily-cleaner@example.test", neighborhoods: "Centro, Lapa",
                                                                   price_per_cleaning: 100)
    [@day, @day + 1].each { |day| create_availability(@cleaner, day.wday) }
    morning = create_property(@host, name: "Refúgio da Praça", neighborhood: "Centro")
    afternoon = create_property(@host, name: "Flat da Travessa", neighborhood: "Lapa")
    @first = cleaning(morning, at(8))
    @second = cleaning(afternoon, at(13, 30))
    @later = cleaning(afternoon, at(11) + 1.day)
    cleaning(morning, at(10), status: :cancelled)
    cleaning(afternoon, at(11), status: :declined)
    @job = opportunity(morning, at(16))
    opportunity(morning, at(13, 30))
    opportunity(morning, at(16) + 1.day)
  end

  teardown do
    Rails.configuration.x.schedule_time_zone = @original_zone
  end

  test "the reported Portuguese question and its English equivalent show only that day's schedule" do
    fallback_calls = stub_router { [200, route_body("cleanings")] }
    questions = {
      "como está minha agenda para o dia 18?" => [/2 limpezas confirmadas/, "Disponível"],
      "How is my schedule for the 18th?" => [/2 confirmed cleanings/, "Available"]
    }

    questions.each do |question, (total, available)|
      result = AssistantQuestion.new(@cleaner, question).result
      assert_equal "schedule_day", result.intent
      summary, *intervals = result.card.lines
      assert_match(total, summary)
      assert_match(/4h.*\$\s*200[.,]00/, summary)
      assert_equal [
        "08:00–10:00 — Refúgio da Praça, Centro",
        "10:00–13:30 — #{available}",
        "13:30–15:30 — Flat da Travessa, Lapa",
        "15:30–18:00 — #{available}"
      ], intervals
      assert_equal([[:opportunity, @job.id]], result.card.map_entries.map { |entry| [entry.kind, entry.record_id] })
    end
    assert_empty fallback_calls
  end

  test "resolves relative and explicit dates against the Brasília calendar" do
    stub_openai
    assert_equal @day - 1, ScheduleClock.today

    ["Como está minha agenda amanhã?", "How is my schedule on Friday?", "Minha agenda na sexta-feira?",
     "What does my schedule look like on December 18, 2026?", "Minha agenda em 2026-12-18?"].each do |question|
      result = AssistantQuestion.new(@cleaner, question).result
      assert_equal "schedule_day", result.intent, question
      assert_equal [@job.id], result.card.map_entries.map(&:record_id), question
    end
    tomorrow = AssistantQuestion.new(@cleaner, "Show me my schedule tomorrow").result
    assert_equal "schedule_day", tomorrow.intent
    assert_equal [@job.id], tomorrow.card.map_entries.map(&:record_id)
    assert_empty @openai_seen.values.flatten
  end

  test "the generic schedule still shows upcoming cleanings across dates" do
    fallback_calls = stub_router { [200, route_body("cleanings")] }
    result = AssistantQuestion.new(@cleaner, "Como está minha agenda?").result

    assert_equal "cleanings", result.intent
    assert_equal [@first, @second, @later], result.card.bookings
    assert_equal 1, fallback_calls.size
  end

  private

  def at(hour, minute = 0)
    @day.in_time_zone.change(hour: hour, min: minute)
  end

  def cleaning(property, start, status: :accepted)
    property.bookings.create!(cleaner: @cleaner, starts_at: start, ends_at: start + 2.hours, status: status)
  end

  def opportunity(property, start)
    JobPost.create!(property: property, starts_at: start, ends_at: start + 2.hours, suggested_price: 100)
  end
end
