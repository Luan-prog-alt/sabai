require "test_helper"

# A medição soma na memória, grava agregado e nunca guarda o que a pessoa digitou.
class ObservabilityTest < ActiveSupport::TestCase
  setup { Observability::Collector.reset! }
  teardown { Observability::Collector.reset! }

  test "measurements of the same thing in the same five minutes become one row" do
    at = Time.zone.local(2030, 1, 7, 10, 2)
    [120, 80, 1500].each do |ms|
      Observability::Collector.record(kind: :request, name: "FaqsController#show", dimension: "2xx", duration_ms: ms,
                                      at: at)
    end
    Observability::Collector.record(kind: :request, name: "FaqsController#show", dimension: "5xx", duration_ms: 10,
                                    at: at)

    rows, errors = Observability::Collector.drain

    assert_empty errors
    ok = rows.find { |row| row[:dimension] == "2xx" }
    assert_equal({ bucket_at: Time.zone.local(2030, 1, 7, 10, 0), kind: "request", name: "FaqsController#show",
                   dimension: "2xx", count: 3, sum_ms: 1700, max_ms: 1500, slow_count: 1 }, ok)
    assert_equal 2, rows.size
    assert_equal [[], []], Observability::Collector.drain
  end

  test "threads add up without losing counts, and unexpected names cannot grow memory forever" do
    8.times.map { Thread.new { 250.times { Observability::Collector.record(kind: :job, name: "SomeJob", dimension: "ok") } } }
     .each(&:join)
    assert_equal(2000, Observability::Collector.drain.first.sum { |row| row[:count] })

    (Observability::Collector::MAX_KEYS + 5).times { |index| Observability::Collector.record(kind: :job, name: "Job#{index}") }
    assert_equal Observability::Collector::MAX_KEYS, Observability::Collector.drain.first.size
    assert_equal 5, Observability::Collector.dropped
  end

  test "flushing adds to the rows already stored instead of replacing them" do
    at = Time.zone.local(2030, 1, 7, 10, 2)
    2.times do
      Observability::Collector.record(kind: :request, name: "FaqsController#show", dimension: "2xx", duration_ms: 100,
                                      at: at)
      Observability::Collector.record(kind: :request, name: "FaqsController#show", dimension: "2xx", duration_ms: 300,
                                      at: at)
      assert_empty Observability::Flusher.flush!
    end

    row = MetricRollup.sole
    assert_equal [4, 800, 300], [row.count, row.sum_ms, row.max_ms]
  end

  test "an error is grouped by class and place, and its message is never stored" do
    2.times { Observability::Collector.record_error(failure("call 21 99999-8888 about Maria"), handled: false, source: "application.action_dispatch") }
    Observability::Collector.record_error(ArgumentError.new("other"), handled: true)
    Observability::Flusher.flush!
    Observability::Collector.record_error(failure("another secret"), handled: false,
                                                                     source: "application.action_dispatch")
    Observability::Flusher.flush!

    group = ErrorGroup.find_by!(error_class: "RuntimeError")
    assert_equal 3, group.occurrences
    assert_match %r{\Atest/models/observability_test\.rb in }, group.location
    assert_no_match(/\d+:in/, group.location)
    assert_equal 2, ErrorGroup.count
    stored = ErrorGroup.all.map { |error| error.attributes.values.join(" ") }.join(" ")
    assert_no_match(/99999|Maria|secret|other/, stored)
  end

  test "Rails.error reports reach the collector, handled or not" do
    Rails.error.handle(RuntimeError) { raise "handled secret" }
    Rails.error.report(failure("reported secret"), handled: false)

    errors = Observability::Collector.drain.last
    assert_equal [true, false], errors.map { |error| error[:handled] }.sort_by(&:to_s).reverse
    assert_no_match(/secret/, errors.to_s)
  end

  test "a failed write of one kind does not lose the other, and a view error keeps one group" do
    Observability::Collector.record(kind: :request, name: "FaqsController#show")
    Observability::Collector.record_error(failure("boom"), handled: false)
    original = MetricRollup.method(:add_up)
    MetricRollup.define_singleton_method(:add_up) { |_rows| raise ActiveRecord::Deadlocked }
    assert_equal [:metrics], Observability::Flusher.flush!
    assert_equal [0, 1], [MetricRollup.count, ErrorGroup.count]

    view_error = RuntimeError.new("x")
    view_error.set_backtrace(["#{Rails.root}/app/views/faqs/show.html.erb:3:in 'ActionView::Base#_app_views_faqs_show_html_erb___4062343_1840'"])
    assert_equal "app/views/faqs/show.html.erb in 'ActionView::Base#_app_views_faqs_show_html_erb'",
                 Observability::Collector.send(:place, view_error)
  ensure
    MetricRollup.define_singleton_method(:add_up, original) if original
  end

  test "old rows are purged and a failing database never raises" do
    MetricRollup.create!(bucket_at: 8.days.ago, kind: "request", name: "Old#show")
    MetricRollup.create!(bucket_at: 6.days.ago, kind: "request", name: "Recent#show")
    ErrorGroup.create!(fingerprint: "old", error_class: "Old", first_seen_at: 100.days.ago, last_seen_at: 91.days.ago)
    Observability::Flusher.purge!

    assert_equal ["Recent#show"], MetricRollup.pluck(:name)
    assert_empty ErrorGroup.all

    Observability::Collector.record(kind: :request, name: "FaqsController#show")
    original = MetricRollup.method(:add_up)
    MetricRollup.define_singleton_method(:add_up) { |_rows| raise ActiveRecord::ConnectionNotEstablished }
    assert_equal [:metrics], Observability::Flusher.flush!
  ensure
    MetricRollup.define_singleton_method(:add_up, original) if original
  end

  test "the report reads totals, slow pages, jobs, assistant outcomes and alerts from the rows" do
    now = Time.current
    MetricRollup.create!(bucket_at: now, kind: "request", name: "Host::BookingsController#index", dimension: "2xx",
                         count: 90, sum_ms: 9000, max_ms: 400)
    MetricRollup.create!(bucket_at: now, kind: "request", name: "SearchesController#show", dimension: "5xx", count: 10,
                         sum_ms: 30_000, max_ms: 5000)
    MetricRollup.create!(bucket_at: 2.days.ago, kind: "request", name: "Old#show", dimension: "5xx", count: 500)
    MetricRollup.create!(bucket_at: now, kind: "job", name: "ReconcileOverdueBookingsJob", dimension: "failed",
                         count: 1, sum_ms: 50, max_ms: 50)
    MetricRollup.create!(bucket_at: now, kind: "assistant", name: "blocked", dimension: "host", count: 2)
    MetricRollup.create!(bucket_at: now, kind: "assistant_guard", name: "phone", count: 2)
    MetricRollup.create!(bucket_at: now, kind: "assistant_retriever", name: "semantic", count: 7)
    MetricRollup.create!(bucket_at: now, kind: "assistant_reply", name: "written", count: 5)
    MetricRollup.create!(bucket_at: now, kind: "assistant_gap", name: "How do I pay the cleaner?", dimension: "host",
                         count: 3)
    MetricRollup.create!(bucket_at: now, kind: "assistant_gap", name: "How do I get paid?", dimension: "cleaner",
                         count: 4)
    MetricRollup.create!(bucket_at: now, kind: "assistant_provider", name: "/v1/chat/completions status=429",
                         count: 2)

    report = Observability::HealthReport.new("24h")

    assert_equal [100, 10, 390], [report.requests_count, report.server_errors_count, report.average_request_ms]
    assert_in_delta 0.1, report.server_error_rate
    assert_equal(["SearchesController#show", 10, 3000], report.slowest_requests.first.then do |row|
      [row.name, row.failed, row.average_ms]
    end)
    assert_equal([["ReconcileOverdueBookingsJob", 1, 1]], report.jobs.map { |row| [row.name, row.count, row.failed] })
    assert_equal({ "blocked" => 2 }, report.assistant_outcomes)
    assert_equal({ "phone" => 2 }, report.assistant_blocks)
    assert_equal({ "semantic" => 7 }, report.assistant_retrievers)
    assert_equal({ "written" => 5 }, report.assistant_replies)
    assert_equal [["How do I get paid?", "cleaner", 4], ["How do I pay the cleaner?", "host", 3]], report.assistant_gaps
    assert_equal [["/v1/chat/completions status=429", 2]], report.assistant_provider_failures
    assert_match(/10.0% of requests failed/, report.alerts.join)
    assert_equal 600, Observability::HealthReport.new("7d").requests_count
    assert_equal "24h", Observability::HealthReport.new("<script>").window
    assert_empty Observability::HealthReport.new("1h").tap { MetricRollup.delete_all }.alerts
  end

  private

  def failure(message)
    raise message
  rescue RuntimeError => e
    e
  end
end
