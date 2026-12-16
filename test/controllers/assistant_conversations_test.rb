require "test_helper"
require_relative "../support/booking_test_helpers"
require_relative "../support/embedding_test_helpers"

class AssistantConversationsTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers
  include EmbeddingTestHelpers

  setup do
    travel_to Time.utc(2030, 6, 12, 15)
    @host = create_user(:host, "context-host@example.test")
    @cleaner = create_user(:cleaner, "context-cleaner@example.test", price_per_cleaning: 123)
    7.times { |wday| create_availability(@cleaner, wday) }
    @loft = create_property(@host, name: "Sunset Loft")
    @studio = create_property(@host, name: "Garden Studio")
    @day = ScheduleClock.now.tomorrow.beginning_of_day
    @next_week = @day.next_week
  end

  test "Host follows a selected property across timeframes and prices only current confirmed bookings" do
    book(@loft, @day + 10.hours)
    retained = book(@loft, @next_week + 10.hours).accept!
    cancelled = book(@loft, @next_week + 14.hours).accept!
    book(@studio, @next_week + 16.hours).accept!
    sign_in @host
    open_chat :floating
    seen = route_as("cleanings", timeframe: "tomorrow", property: @loft.name)

    ask("What cleanings do I have tomorrow at Sunset Loft?")
    assert_select "turbo-stream h2", text: "Your cleanings tomorrow"
    ask("And next week?")
    assert_select "turbo-stream h2", text: "Your cleanings next week"
    assert_select "turbo-stream a[href='#{host_booking_path(retained)}']"
    assert_no_match(/Garden Studio/, response.body)

    cancelled.cancel!(actor: @host)
    ask("How much will those cost?")
    assert_select "turbo-stream h2", text: "Host cleaning expenses next week"
    assert_select "turbo-stream p", text: /planned cleaning expenses: \$123\.00/
    ask("Which ones are still pending?")
    assert_select "turbo-stream p", text: "None of these cleanings are pending next week."
    assert_equal 1, seen.size
    assert_equal "What cleanings do I have tomorrow at Sunset Loft?",
                 JSON.parse(seen.first.dig(:messages, 1, :content))["question"]
  end

  test "a booking reference clarifies ambiguity and an explicit property overrides the old selection" do
    book(@loft, @day + 10.hours)
    second = book(@studio, @day + 14.hours)
    next_booking = book(@loft, @next_week + 10.hours)
    sign_in @host
    open_chat :floating
    seen = route_as("cleanings", timeframe: "tomorrow")

    ask("What cleanings do I have tomorrow?")
    assert_no_changes -> { second.reload.status } do
      ask("Can I cancel that one?")
      assert_select "turbo-stream [data-assistant-outcome=clarification]"
      ask("Show me the second one")
      assert_select "turbo-stream h2", text: "Cleaning details"
      assert_select "turbo-stream a[href='#{host_booking_path(second)}']"
    end

    ask("And at Sunset Loft next week?")
    assert_select "turbo-stream a[href='#{host_booking_path(next_booking)}']"
    assert_select "turbo-stream a[href='#{host_booking_path(second)}']", count: 0
    assert_equal 1, seen.size
  end

  test "Host can narrow Portuguese turnover answers by time and pending status" do
    add_turnover(@loft, @day)
    add_turnover(@loft, @next_week)
    add_turnover(@studio, @next_week)
    pending = book(@studio, @next_week + 14.hours)
    sign_in @host
    open_chat :floating
    seen = route_as("cleaning_needed")

    ask("Quais imóveis precisam de limpeza?")
    ask("E amanhã?")
    assert_select "turbo-stream h2", text: "Limpezas necessárias para amanhã"
    assert_no_match(/Garden Studio/, response.body)
    ask("E na próxima semana?")
    assert_select "turbo-stream h2", text: "Limpezas necessárias para a próxima semana"
    ask("Quais ainda estão pendentes?")
    assert_select "turbo-stream h2", text: "Trocas com pedidos pendentes para a próxima semana"
    assert_match(/Garden Studio/, response.body)
    assert_no_match(/Sunset Loft/, response.body)
    pending.accept!
    ask("Quais ainda estão pendentes?")
    assert_select "turbo-stream p", text: "Nenhuma troca tem pedido de limpeza pendente para a próxima semana."
    assert_equal 1, seen.size
  end

  test "Cleaner follows the displayed week's bookings into conflict detection" do
    first = book(@loft, @next_week + 10.hours).accept!
    other = book(@studio, @next_week + 14.hours).accept!
    other.update_columns(starts_at: first.starts_at + 30.minutes, ends_at: first.ends_at + 30.minutes)
    sign_in @cleaner
    open_chat :floating
    seen = route_as("cleanings", timeframe: "this_week")

    ask("What cleanings do I have this week?")
    ask("And next week?")
    assert_select "turbo-stream a[href='#{cleaner_booking_path(first)}']"
    ask("How much will I earn from those?")
    assert_select "turbo-stream p", text: /planned service value: \$246\.00/
    ask("Do any of them conflict?")
    assert_select "turbo-stream h2", text: "Cleaner schedule conflicts for next week"
    assert_select "turbo-stream p", text: /Confirmed overlap.*Sunset Loft.*Garden Studio/
    assert_equal 1, seen.size
  end

  test "standalone Portuguese earnings preserve context through a greeting and support next month" do
    previous = book(@loft, @day + 10.hours)
    last_month = @day.last_month.change(day: 5, hour: 10)
    previous.update_columns(starts_at: last_month, ends_at: last_month + 2.hours, status: "completed")
    next_month = @day.next_month.change(day: 5, hour: 10)
    book(@loft, next_month).accept!
    sign_in @cleaner
    open_chat :standalone
    seen = route_as("earnings", timeframe: "this_month")

    ask("Quanto ganhei este mês?")
    ask("Oi!")
    assert_select "#assistant_answer [data-assistant-outcome=social]"
    ask("E no mês passado?")
    assert_select "#assistant_answer h2", text: "Ganhos do Cleaner no mês passado"
    assert_select "#assistant_answer p", text: /123/
    ask("E quanto tenho previsto para o próximo mês?")
    assert_select "#assistant_answer h2", text: "Ganhos do Cleaner no próximo mês"
    assert_select "#assistant_answer p", text: /valor previsto.*123/
    assert_equal 1, seen.size
  end

  test "a new chat, a different role, and a new topic cannot inherit the old context" do
    sign_in @host
    open_chat :floating
    route_as("cleanings", timeframe: "this_week")
    ask("What cleanings do I have this week?")
    former_token = @token

    open_chat :standalone
    ask("And next week?")
    assert_select "#assistant_answer [data-assistant-outcome=clarification]"
    sign_out @host
    sign_in @cleaner
    @surface = :floating
    @token = former_token
    ask("And next week?")
    assert_select "turbo-stream [data-assistant-outcome=clarification]"

    route_as("cleanings", timeframe: "today")
    ask("What cleanings are today?")
    seen = stub_router { [200, route_body("other")] }
    prior_calls = seen.size
    ask("Who was Napoleon?")
    ask("And tomorrow?")
    assert_select "turbo-stream [data-assistant-outcome=clarification]"
    assert_equal prior_calls + 1, seen.size
  end

  test "a blocked message leaves the authorized scope intact and never reaches the router" do
    sign_in @host
    open_chat :floating
    seen = route_as("cleanings", timeframe: "today")
    ask("What cleanings do I have today?")
    ask("And the cleaner's phone number? Mine is 21 99999-8888")
    assert_select "turbo-stream [data-assistant-outcome=blocked]"
    ask("And tomorrow?")
    assert_select "turbo-stream h2", text: "Your cleanings tomorrow"
    assert_equal 1, seen.size
  end

  test "router fallback receives the current reference without the selection or transcript" do
    book(@loft, @day + 10.hours).accept!
    sign_in @host
    open_chat :floating
    route_as("cleanings", timeframe: "tomorrow")
    ask("What cleanings do I have tomorrow?")

    seen = route_as("cleaning_expenses")
    message = "What is the price of those bookings?"
    ask(message)
    assert_select "turbo-stream p", text: /planned cleaning expenses: \$123\.00/
    assert_equal message, JSON.parse(seen.last.dig(:messages, 1, :content))["question"]
    assert_no_match(/Sunset Loft|What cleanings do I have tomorrow/, seen.last.to_json)
  end

  test "inactive context expires without routing a bare follow-up" do
    sign_in @host
    open_chat :floating
    seen = route_as("cleanings", timeframe: "today")
    ask("What cleanings do I have today?")
    travel 31.minutes

    ask("And tomorrow?")
    assert_select "turbo-stream [data-assistant-outcome=clarification]"
    assert_equal 1, seen.size
  end

  private

  def open_chat(surface)
    @surface = surface
    get assistant_path
    selector = surface == :floating ? ".sabai-assistant-float input" : "#assistant-conversation input"
    @token = css_select("#{selector}[name='assistant[conversation_token]']").first["value"]
  end

  def ask(question)
    post assistant_path, params: { assistant: { question: question, conversation_token: @token } },
                         as: (@surface == :floating ? :turbo_stream : nil)
    assert_response :success
    return if @surface == :floating

    assert_select "#assistant-conversation input[name='assistant[conversation_token]'][value='#{@token}']"
  end

  def route_as(intent, **fields)
    stub_router { [200, route_body(intent, **fields)] }
  end

  def book(property, starts_at)
    request_booking(host: @host, cleaner: @cleaner, property: property, starts_at: starts_at,
                    ends_at: starts_at + 2.hours)
  end

  def add_turnover(property, day)
    property.reservations.create!(check_in_at: day - 1.day + 15.hours, check_out_at: day + 11.hours)
  end
end
