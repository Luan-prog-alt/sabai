require "test_helper"
require_relative "../support/booking_test_helpers"

# Painel de teste e QA: só o admin vê; visitas por página guardam o perfil, nunca a pessoa.
class AdminQaTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    Observability::Collector.reset!
    @host = create_user(:host, "qa-host@example.test", name: "Quiteria Host")
    @cleaner = create_user(:cleaner, "qa-cleaner@example.test", name: "Carla Cleaner")
    @admin = create_user(:admin, "qa-admin@example.test")
  end

  teardown { Observability::Collector.reset! }

  test "only admins open the QA panel" do
    get admin_qa_path
    assert_redirected_to new_user_session_path

    sign_in @host
    get admin_qa_path
    assert_redirected_to root_path
    sign_out @host

    sign_in @admin
    get admin_root_path
    assert_select "a[href='#{admin_qa_path}']", text: "Test and QA"
    get admin_qa_path
    assert_response :success
    assert_match(/no-store/, response.headers["Cache-Control"])
    assert_select "#qa-platform", text: /Rails.*#{Regexp.escape(Rails.version)}.*Schema version/m
    assert_select "#qa-platform a[href='#{Observability::PlatformSnapshot::REPOSITORY}/pulls']"
    assert_select "#qa-test-as", text: /No admin has entered an account yet/
    assert_select "a[aria-current=true]", text: "Last 24h"
    assert_select "#heatmap tbody tr", Observability::TrafficReport::HEAT_DAYS
    get admin_qa_path(window: "nonsense", measure: "nonsense")
    assert_select "a[aria-current=true]", text: "Requests"
  end

  test "page views count pages by profile and never the person, the admin or anything typed" do
    get new_user_session_path
    get new_user_session_path, headers: { "Sec-Purpose" => "prefetch" }
    get root_path, headers: { "Turbo-Frame" => "anything" }
    sign_in @host
    get faq_path
    get search_path(q: "private search words")
    post assistant_path, params: { assistant: { question: "como cancelo uma limpeza?" } }
    get "/support_tickets/999999"
    sign_out @host
    sign_in @cleaner
    get faq_path
    sign_out @cleaner
    sign_in @admin
    get admin_root_path
    Observability::Flusher.flush!

    views = MetricRollup.where(kind: "page_view").pluck(:name, :dimension, :count)
    assert_includes views, ["Devise::SessionsController#new", "visitor", 1]
    assert_includes views, ["FaqsController#show", "host", 1]
    assert_includes views, ["FaqsController#show", "cleaner", 1]
    assert_includes views, ["SearchesController#show", "host", 1]
    assert_empty(views.select { |name, role, _| name.start_with?("Admin::", "Assistants", "SupportTickets") || role == "admin" })

    stored = MetricRollup.all.map { |row| row.attributes.values.join(" ") }.join(" ")
    assert_no_match(/private search|cancelo|Quiteria|Carla|qa-host|qa-cleaner|999999|#{@host.id}@/, stored)

    get admin_qa_path
    assert_select "#qa-page-views .sabai-metric", text: /Visitors\s*1/
    assert_select "#qa-page-views .sabai-metric", text: /Hosts\s*2/
    assert_select "#page-views tr", text: /FaqsController#show\s+0\s+1\s+1\s+2/
  end

  test "faults list actions with server errors or slow responses and the heat map follows the local hour" do
    at = Time.utc(2026, 12, 14, 2, 10)
    settings = Rails.configuration.x
    previous_zone = settings.schedule_time_zone
    settings.schedule_time_zone = "Brasilia"
    travel_to Time.utc(2026, 12, 14, 12) do
      MetricRollup.add_up([
        rollup(at, "Host::BookingsController#create", "5xx", count: 3, sum_ms: 600),
        rollup(at, "Host::BookingsController#create", "2xx", count: 7, sum_ms: 9000, slow_count: 2),
        rollup(at, "FaqsController#show", "4xx", count: 40, sum_ms: 400),
        rollup(at, "PagesController#home", "2xx", count: 90, sum_ms: 900)
      ])
      report = Observability::TrafficReport.new("24h", "errors")
      assert_equal ["Host::BookingsController#create"], report.faults.map(&:name)
      fault = report.faults.first
      assert_equal [10, 3, 0, 2, 960], [fault.count, fault.server_errors, fault.client_errors, fault.slow, fault.average_ms]

      # 02:10 UTC é 23:10 do dia anterior em Brasília.
      heat = report.heatmap
      assert_equal 3, heat.value(Date.new(2026, 12, 13), 23)
      assert_equal 0, heat.value(Date.new(2026, 12, 14), 2)
      assert_equal Observability::TrafficReport::HEAT_LEVELS, heat.level(Date.new(2026, 12, 13), 23)
      assert_equal 140, Observability::TrafficReport.new("24h").heatmap.value(Date.new(2026, 12, 13), 23)
      assert_equal 2, Observability::TrafficReport.new("24h", "slow").heatmap.max

      sign_in @admin
      get admin_qa_path(measure: "errors")
      assert_select "#faults tbody tr", 1
      assert_select "#faults td.text-danger", text: "3"
      assert_select "#heatmap td[data-level='4']", text: "3"
    end
  ensure
    settings.schedule_time_zone = previous_zone
  end

  private

  def rollup(at, name, dimension, count:, sum_ms:, slow_count: 0)
    { bucket_at: at, kind: "request", name: name, dimension: dimension, count: count, sum_ms: sum_ms,
      max_ms: sum_ms, slow_count: slow_count }
  end
end
