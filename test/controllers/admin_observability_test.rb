require "test_helper"
require_relative "../support/booking_test_helpers"
require_relative "../support/embedding_test_helpers"

# Saúde da plataforma: só o admin vê, e o que entra são nomes de código e contagens.
class AdminObservabilityTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers
  include EmbeddingTestHelpers

  setup do
    Observability::Collector.reset!
    @host = create_user(:host, "health-host@example.test", name: "Helena Host")
    @admin = create_user(:admin, "health-admin@example.test")
  end

  teardown { Observability::Collector.reset! }

  test "only admins open the health page" do
    get admin_observability_path
    assert_redirected_to new_user_session_path

    sign_in @host
    get admin_observability_path
    assert_redirected_to root_path
    sign_out @host

    sign_in @admin
    get admin_root_path
    assert_select "a[href='#{admin_observability_path}']", text: "Platform health"
    get admin_observability_path
    assert_response :success
    assert_match(/no-store/, response.headers["Cache-Control"])
    assert_select "#health-alerts[role=status]", text: /No alerts/
    assert_select "a[aria-current=true]", text: "Last 24h"
    get admin_observability_path(window: "nonsense")
    assert_select "a[aria-current=true]", text: "Last 24h"
  end

  test "the landing chat is counted by outcome and suggested profile, never by what was typed" do
    VisitorChatsController::RATE_STORE.clear
    stub_visitor { [200, visitor_body("Sabai connects hosts and cleaners.", audience: "cleaner")] }
    post visitor_chat_path, params: { visitor_chat: { question: "sou diarista, private landing words" } }
    post visitor_chat_path, params: { visitor_chat: { question: "meu telefone é 21 99999-8888" } }
    Observability::Flusher.flush!

    counted = MetricRollup.where(kind: "visitor_chat").pluck(:name, :dimension, :count)
    assert_equal [["answered", "cleaner", 1], ["blocked", "", 1]], counted.sort
    assert_equal ["phone"], MetricRollup.where(kind: "visitor_chat_guard").pluck(:name)
    assert_equal 1, MetricRollup.where(kind: VisitorBudget::KIND).sum(:count)
    stored = MetricRollup.all.map { |row| row.attributes.values.join(" ") }.join(" ")
    assert_no_match(/private landing words|99999|diarista/, stored)

    sign_in @admin
    get admin_observability_path
    assert_select "#visitor-chat",
                  text: /answered 1.*blocked 1.*cleaner 1.*AI calls in this period: 1.*Today: 1 of 300/m
  end

  test "requests and assistant answers are measured by code names, never by what was typed" do
    sign_in @host
    get faq_path
    get search_path(q: "private search words")
    post assistant_path, params: { assistant: { question: "meu telefone é 21 99999-8888" } }
    post assistant_path, params: { assistant: { question: "como cancelo uma limpeza?" } }
    get "/support_tickets/999999"
    sign_out @host
    get faq_path
    Observability::Flusher.flush!

    names = MetricRollup.where(kind: "request").pluck(:name, :dimension)
    assert_includes names, ["FaqsController#show", "2xx"]
    assert_includes names, ["AssistantsController#create", "2xx"]
    assert_includes names, ["SupportTicketsController#show", "4xx"]
    assert_equal %w[2xx 4xx], names.map(&:last).uniq.sort
    assert_equal({ "blocked" => 1, "answered" => 1 }, MetricRollup.where(kind: "assistant").group(:name).sum(:count))
    assert_equal ["phone"], MetricRollup.where(kind: "assistant_guard").pluck(:name)

    stored = (MetricRollup.all + ErrorGroup.all).map { |row| row.attributes.values.join(" ") }.join(" ")
    assert_no_match(/private search|99999|cancelo|Helena|health-host|999999/, stored)
  end

  test "the page shows the numbers, the errors and the alerts" do
    MetricRollup.create!(bucket_at: Time.current, kind: "request", name: "SearchesController#show", dimension: "5xx",
                         count: 60, sum_ms: 6000, max_ms: 900)
    MetricRollup.create!(bucket_at: Time.current, kind: "assistant", name: "answered", dimension: "host", count: 4)
    ErrorGroup.create!(fingerprint: "abc", error_class: "NoMethodError", location: "app/models/search.rb in 'results'",
                       source: "application.action_dispatch", occurrences: 60, first_seen_at: 1.hour.ago,
                       last_seen_at: 1.minute.ago)

    sign_in @admin
    get admin_observability_path(window: "24h")

    assert_select "#health-alerts [role=alert]", text: /100.0% of requests failed/
    assert_select "#health-alerts [role=alert]", text: /1 unhandled error group/
    assert_select "td", text: "SearchesController#show"
    assert_select "td", text: /NoMethodError/
    assert_select ".sabai-metric dd", text: "4"
    assert_select "#assistant-rag, #assistant-gaps, #assistant-provider", count: 0
  end

  test "questions about the account are counted by intent, never by what was typed" do
    sign_in @host
    stub_router { [200, route_body("summary", timeframe: "this_month")] }
    post assistant_path, params: { assistant: { question: "quanto gastei em dezembro no meu loft particular?" } }
    Observability::Flusher.flush!
    sign_out @host

    assert_equal [%w[summary host]], MetricRollup.where(kind: "assistant_intent").pluck(:name, :dimension)
    assert_equal({ "data" => 1 }, MetricRollup.where(kind: "assistant").group(:name).sum(:count))
    stored = MetricRollup.all.map { |row| row.attributes.values.join(" ") }.join(" ")
    assert_no_match(/gastei|loft|particular|Helena/, stored)

    sign_in @admin
    get admin_observability_path
    assert_select "#assistant-intents", text: /summary 1/
    assert_select ".sabai-metric", text: /Answered from the account/
  end

  test "provider failures show even when nobody asked, and stale help vectors raise an alert" do
    MetricRollup.create!(bucket_at: Time.current, kind: "assistant_provider", name: "/v1/embeddings status=500",
                         count: 1)
    sign_in @admin
    get admin_observability_path
    assert_select "#assistant-provider", text: %r{/v1/embeddings status=500 \(1\)}
    assert_select "#health-alerts [role=alert]", count: 0

    stub_embeddings { [500, "{}"] }
    get admin_observability_path
    assert_select "#health-alerts [role=alert]", text: /help vectors are out of date for host and cleaner/

    stub_semantic_search
    get admin_observability_path
    assert_select "#health-alerts [role=alert]", count: 0
  end

  test "the assistant section shows how answers were found, the gaps of the help page and provider failures" do
    sign_in @host
    stub_semantic_search
    stub_chat { [200, chat_body("NO_ANSWER")] }
    post assistant_path, params: { assistant: { question: "minha pergunta particular sobre reembolso" } }
    stub_chat { [200, chat_body("Yes, up to 4 hours before.")] }
    post assistant_path, params: { assistant: { question: "como cancelo uma limpeza?" } }
    stub_chat { [429, "{}"] }
    post assistant_path, params: { assistant: { question: "posso cancelar uma limpeza?" } }
    Observability::Flusher.flush!
    sign_out @host

    gaps = MetricRollup.where(kind: "assistant_gap").pluck(:name, :dimension, :count)
    assert_equal [[AssistantQuestion::OUTSIDE, "host", 1]], gaps
    stored = MetricRollup.all.map { |row| row.attributes.values.join(" ") }.join(" ")
    assert_no_match(/particular|reembolso|cancelo|Helena/, stored)

    sign_in @admin
    get admin_observability_path
    assert_select "#assistant-rag", text: /by words 3.*written by AI: 1 of 2/i
    assert_select "#assistant-gaps td", text: AssistantQuestion::OUTSIDE
    assert_select "#assistant-gaps td", text: "host"
    assert_select "#assistant-provider", text: %r{/v1/chat/completions status=429 \(1\)}
  end

  private

  # Indexa a ajuda com um eixo por entrada. Toda pergunta recebe um eixo que não é de ninguém:
  # a busca pelo sentido roda, não acha nada e a busca por palavras responde.
  def stub_semantic_search
    axes = {}
    stub_embeddings do |payload|
      [200, embedding_body(payload[:input].map { |text| axis_vector(axes[text] ||= axes.size) })]
    end
    KnowledgeIndex.rebuild!
  end
end
