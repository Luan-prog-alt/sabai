require "test_helper"
require_relative "../support/booking_test_helpers"

# Saúde da plataforma: só o admin vê, e o que entra são nomes de código e contagens.
class AdminObservabilityTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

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
  end
end
