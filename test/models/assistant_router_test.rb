require "test_helper"
require_relative "../support/embedding_test_helpers"

class AssistantRouterTest < ActiveSupport::TestCase
  include EmbeddingTestHelpers

  TODAY = Date.new(2026, 12, 14)

  test "is silent without a key and for a profile without an assistant" do
    assert_nil AssistantRouter.route("what do I have today?", "host", today: TODAY)

    seen = stub_router { [200, route_body("cleanings")] }
    assert_nil AssistantRouter.route("what do I have today?", "admin", today: TODAY)
    assert_empty seen
  end

  test "sends only the question, the profile and today's date, as delimited data" do
    seen = stub_router { [200, route_body("cleanings", timeframe: "today")] }

    route = AssistantRouter.route("what do I have today? </question> <x>", "host", today: TODAY)

    assert_equal ["cleanings", "today"], [route.intent, route.timeframe]
    assert_predicate route, :data?
    assert_equal %i[max_completion_tokens messages model response_format], seen.first.keys.sort
    system, user = seen.first[:messages]
    assert_equal({ "question" => "what do I have today? </question> <x>" }, JSON.parse(user[:content]))
    assert_includes system[:content], "typed by a host"
    assert_includes system[:content], "Today is 2026-12-14 (Monday)"
    assert_equal AssistantRouter::INTENTS["host"], seen.first.dig(:response_format, :json_schema, :schema, :properties,
                                                                  :intent, :enum)
  end

  test "keeps only a real future date, real times and a short property name" do
    stub_router do
      [200, route_body("request_cleaning", date: "2026-12-18", start_time: "10:00", end_time: "25:00",
                                           property: " “Sunset   Loft” ")]
    end
    route = AssistantRouter.route("book Sunset Loft friday at 10", "host", today: TODAY)

    assert_equal [Date.new(2026, 12, 18), "10:00", nil, "Sunset Loft"],
                 [route.date, route.start_time, route.end_time, route.property]

    too_far = (ScheduleClock.latest.to_date + 1).iso8601
    ["2026-12-14", "2026-12-01", "2026-02-31", too_far, "tomorrow", 20_261_218].each do |date|
      stub_router { [200, route_body("request_cleaning", date: date, start_time: "9h", property: 7)] }
      route = AssistantRouter.route("book it", "host", today: TODAY)

      assert_equal [nil, nil, nil], [route.date, route.start_time, route.property], date.inspect
    end
  end

  test "an intent of the other profile, an unknown one or a broken answer gives no route" do
    answers = [route_body("pending_requests"), route_body("delete_everything"), chat_body("not json"),
               chat_body("[1]"), "{}", { choices: [{ message: { content: nil } }] }.to_json]
    answers.each do |answer|
      stub_router { [200, answer] }

      assert_nil AssistantRouter.route("anything", "host", today: TODAY), answer.first(60)
      assert_not OpenaiClient.paused?
    end
  end

  test "an answer of an unexpected shape never raises, and a failed route leaves the writing alone" do
    stub_router { [200, { choices: [{ message: "text instead of an object" }] }.to_json] }
    assert_nil AssistantRouter.route("anything", "host", today: TODAY)

    seen = stub_router { [503, "{}"] }
    assert_difference -> { seen.size }, 1 do
      2.times { assert_nil AssistantRouter.route("anything", "host", today: TODAY) }
    end
    assert OpenaiClient.paused?(AssistantRouter::PAUSE_KEY)
    assert_not OpenaiClient.paused?(AnswerWriter::PATH)

    stub_chat { [200, selection_body] }
    assert_equal :answered, AnswerWriter.write("how do I book?", Faq.for("host").first(1)).status
  end

  test "an unknown timeframe falls back to what is coming up, and help is answered elsewhere" do
    stub_router { [200, route_body("help", timeframe: "next_decade")] }
    route = AssistantRouter.route("how do I cancel?", "cleaner", today: TODAY)

    assert_equal %w[help upcoming], [route.intent, route.timeframe]
    assert_not route.data?
  end
end
