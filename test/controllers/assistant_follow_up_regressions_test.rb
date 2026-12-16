require "test_helper"
require_relative "../support/booking_test_helpers"
require_relative "../support/embedding_test_helpers"

class AssistantFollowUpRegressionsTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers
  include EmbeddingTestHelpers

  setup do
    travel_to Time.utc(2030, 6, 12, 15)
    @host = create_user(:host, "follow-up-host@example.test")
    @cleaner = create_user(:cleaner, "follow-up-cleaner@example.test")
    @day = ScheduleClock.now.tomorrow.beginning_of_day
    create_availability(@cleaner, @day.wday)
  end

  test "Portuguese clarification preserves the displayed pending booking order for an ordinal" do
    first = book("Sunset Loft", 10)
    second = book("Garden Studio", 14)
    open_floating_chat(@host)
    seen = stub_router do |payload|
      question = JSON.parse(payload.dig(:messages, 1, :content)).fetch("question")
      [200, route_body(question == "Quais pedidos estão pendentes?" ? "pending_requests" : "help")]
    end

    ask("Quais pedidos estão pendentes?")
    assert_select "turbo-stream a[href='#{host_booking_path(first)}']"
    assert_select "turbo-stream a[href='#{host_booking_path(second)}']"
    ask("e essa?")
    assert_select "turbo-stream [data-assistant-outcome=clarification]"
    assert_select "turbo-stream form[action='#{support_tickets_path}']", count: 0

    second.accept!
    ask("me fala sobre a segunda pendencia")
    assert_select "turbo-stream [data-assistant-outcome=data] h2", text: "Detalhes da limpeza"
    assert_select "turbo-stream a[href='#{host_booking_path(second)}']"
    assert_select "turbo-stream a[href='#{host_booking_path(first)}']", count: 0
    assert_select "turbo-stream form[action='#{support_tickets_path}']", count: 0
    ask("me fala sobre a segunda pendência")
    assert_select "turbo-stream [data-assistant-outcome=clarification]"
    assert_equal 1, seen.size
  end

  test "a short Cleaner conflict query keeps Portuguese until the user switches to English" do
    first = book("Sunset Loft", 10).accept!
    second = book("Garden Studio", 14).accept!
    second.update_columns(starts_at: first.starts_at + 30.minutes, ends_at: first.ends_at + 30.minutes)
    open_floating_chat(@cleaner)
    stub_router do |payload|
      question = JSON.parse(payload.dig(:messages, 1, :content)).fetch("question")
      intent = question == "Quais limpezas tenho amanhã?" ? "cleanings" : "schedule_conflicts"
      [200, route_body(intent, timeframe: "tomorrow")]
    end

    ask("Quais limpezas tenho amanhã?")
    assert_select "turbo-stream h2", text: "Suas limpezas amanhã"
    ask("algum conflito?")
    assert_select "turbo-stream h2", text: "Conflitos na agenda do Cleaner para amanhã"
    assert_select "turbo-stream p", text: /Sobreposição confirmada/
    ask("Do I have any schedule conflicts tomorrow?")
    assert_select "turbo-stream h2", text: "Cleaner schedule conflicts for tomorrow"
    ask("Oi!")
    ask("algum conflito?")
    assert_select "turbo-stream h2", text: "Conflitos na agenda do Cleaner para amanhã"
  end

  private

  def book(name, hour)
    request_booking(host: @host, cleaner: @cleaner, property: create_property(@host, name: name),
                    starts_at: @day + hour.hours, ends_at: @day + (hour + 2).hours)
  end

  def open_floating_chat(user)
    sign_in user
    get assistant_path
    @token = css_select(".sabai-assistant-float input[name='assistant[conversation_token]']").first["value"]
  end

  def ask(question)
    post assistant_path, params: { assistant: { question: question, conversation_token: @token } }, as: :turbo_stream
    assert_response :success
  end
end
