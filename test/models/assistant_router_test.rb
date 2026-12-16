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
    answers = [route_body("find_jobs"), route_body("delete_everything"), chat_body("not json"),
               chat_body("[1]"), "{}", { choices: [{ message: { content: nil } }] }.to_json]
    answers.each do |answer|
      stub_router { [200, answer] }

      assert_nil AssistantRouter.route("anything", "host", today: TODAY), answer.first(60)
      assert_not OpenaiClient.paused?
    end
  end

  test "role intents are cataloged in both languages and the catalog has no remaining disabled intents" do
    expected_disabled = {
      "host" => [],
      "cleaner" => []
    }
    assert_equal expected_disabled, AssistantRouter::DISABLED_INTENTS
    expected_disabled.each do |role, disabled|
      assert_equal AssistantRouter::INTENTS.fetch(role) + disabled, AssistantRouter::INTENT_CATALOG.fetch(role)
      assert_empty AssistantRouter::INTENTS.fetch(role) & disabled
    end

    AssistantRouter::FUTURE_INTENT_DESCRIPTIONS.except("pending_requests").each do |intent, translations|
      assert_equal %w[en pt-BR], translations.keys.sort
      assert translations.values.all?(&:present?), intent
      assert_equal translations.fetch("en"), AssistantRouter::DESCRIPTIONS.fetch(intent)
    end
  end

  test "only Cleaner can route schedule conflicts and the requested timeframe is preserved" do
    stub_router { [200, route_body("schedule_conflicts", timeframe: "next_week")] }
    route = AssistantRouter.route("Tenho conflitos na próxima semana?", "cleaner", today: TODAY)
    assert_equal ["schedule_conflicts", "next_week"], [route.intent, route.timeframe]
    assert_nil AssistantRouter.route("Do I have schedule conflicts next week?", "host", today: TODAY)
  end

  test "host expenses and cleaner earnings are enabled only for their own roles" do
    { "host" => "cleaning_expenses", "cleaner" => "earnings" }.each do |role, intent|
      seen = stub_router { [200, route_body(intent, timeframe: "last_month")] }
      route = AssistantRouter.route("How much this month?", role, today: TODAY)

      assert_equal [intent, "last_month"], [route.intent, route.timeframe]
      assert_includes seen.last.dig(:messages, 0, :content), "#{intent}: as a #{role.capitalize},"
      schema = seen.last.dig(:response_format, :json_schema, :schema, :properties, :intent, :enum)
      assert_includes schema, intent

      wrong_role = role == "host" ? "cleaner" : "host"
      stub_router { [200, route_body(intent)] }
      assert_nil AssistantRouter.route("How much did I earn?", wrong_role, today: TODAY)
    end
  end

  test "host and cleaner pending requests routing describes whose response is awaited" do
    { "host" => "wants to see their cleaning requests waiting for cleaners to respond",
      "cleaner" => "wants to see cleaning requests waiting for their own response" }.each do |role, phrase|
      seen = stub_router { [200, route_body("pending_requests")] }
      route = AssistantRouter.route("Which cleaning requests are waiting?", role, today: TODAY)

      assert_equal "pending_requests", route.intent
      system = seen.last.dig(:messages, 0, :content)
      assert_includes system, "pending_requests: #{phrase}"
      route_schema = seen.last.dig(:response_format, :json_schema, :schema, :properties, :intent, :enum)
      assert_equal AssistantRouter::INTENTS.fetch(role), route_schema
    end
    assert_equal "quer ver os pedidos de limpeza aguardando resposta dos profissionais",
                 AssistantRouter::PENDING_REQUESTS_DESCRIPTIONS.dig("host", "pt-BR")
    assert_equal "quer ver os pedidos de limpeza aguardando sua própria resposta para aceitar ou recusar",
                 AssistantRouter::PENDING_REQUESTS_DESCRIPTIONS.dig("cleaner", "pt-BR")
  end

  test "host cleaning needs route in Portuguese and preserve the requested timeframe" do
    seen = stub_router { [200, route_body("cleaning_needed", timeframe: "tomorrow")] }
    route = AssistantRouter.route("Quais imóveis precisam de limpeza amanhã?", "host", today: TODAY)

    assert_equal ["cleaning_needed", "tomorrow"], [route.intent, route.timeframe]
    route_schema = seen.last.dig(:response_format, :json_schema, :schema, :properties, :intent, :enum)
    assert_includes route_schema, "cleaning_needed"
    assert_includes seen.last.dig(:messages, 0, :content), AssistantRouter::DESCRIPTIONS.fetch("cleaning_needed")
    assert_nil AssistantRouter.route("Which properties need cleaning tomorrow?", "cleaner", today: TODAY)
  end

  test "host turnover conflicts route in Portuguese and preserve the requested timeframe" do
    seen = stub_router { [200, route_body("turnover_conflicts", timeframe: "tomorrow")] }
    route = AssistantRouter.route("Quais conflitos de turnover existem amanhã?", "host", today: TODAY)

    assert_equal ["turnover_conflicts", "tomorrow"], [route.intent, route.timeframe]
    route_schema = seen.last.dig(:response_format, :json_schema, :schema, :properties, :intent, :enum)
    assert_includes route_schema, "turnover_conflicts"
    assert_includes seen.last.dig(:messages, 0, :content), AssistantRouter::DESCRIPTIONS.fetch("turnover_conflicts")
    assert_nil AssistantRouter.route("Which turnovers conflict tomorrow?", "cleaner", today: TODAY)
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
