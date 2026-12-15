require "test_helper"
require_relative "../support/booking_test_helpers"

class AssistantFinancialSummaryTest < ActiveSupport::TestCase
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "financial-summary-host@example.test")
    @other_host = create_user(:host, "financial-summary-other-host@example.test")
    @cleaner = create_user(:cleaner, "financial-summary-cleaner@example.test")
    @other_cleaner = create_user(:cleaner, "financial-summary-other-cleaner@example.test")
    [@cleaner, @other_cleaner].each { |cleaner| 7.times { |wday| create_availability(cleaner, wday) } }
    @property = create_property(@host, name: "Sunset Loft")
    @other_property = create_property(@other_host, name: "Other Host Villa")
    @day = ScheduleClock.now.beginning_of_day + 3.days
  end

  test "Host expenses and Cleaner earnings apply timeframe, status and authorization scopes" do
    now = ScheduleClock.now
    month_start = now.beginning_of_month + 10.hours
    last_month = now.beginning_of_month.prev_month + 10.hours
    financial_booking(host: @host, cleaner: @cleaner, property: @property,
                      starts_at: month_start, price: 120, status: "completed")
    financial_booking(host: @host, cleaner: @other_cleaner, property: @property,
                      starts_at: month_start + 1.day, price: 60, status: "completed")
    financial_booking(host: @other_host, cleaner: @cleaner, property: @other_property,
                      starts_at: month_start + 2.days, price: 900, status: "completed")
    financial_booking(host: @host, cleaner: @cleaner, property: @property,
                      starts_at: last_month, price: 75, status: "completed")
    financial_booking(host: @host, cleaner: @cleaner, property: @property,
                      starts_at: now + 2.hours, price: 40, status: "accepted")
    financial_booking(host: @host, cleaner: @cleaner, property: @property,
                      starts_at: now + 3.hours, price: 30, status: "pending")
    %w[declined cancelled in_progress].each_with_index do |status, index|
      financial_booking(host: @host, cleaner: @cleaner, property: @property,
                        starts_at: now + (index + 4).hours, price: 500 + index, status: status)
    end

    host_month = card(@host, "cleaning_expenses", timeframe: "this_month", now: now)
    cleaner_month = card(@cleaner, "earnings", timeframe: "this_month", now: now)
    host_upcoming = card(@host, "cleaning_expenses", timeframe: "upcoming", now: now)

    assert_equal "Host cleaning expenses this month", host_month.title
    assert_equal "Host cleaning expenses for upcoming cleanings", host_upcoming.title
    assert_includes host_month.lines.first, money(180)
    assert_includes cleaner_month.lines.first, money(1_020)
    assert_not_includes host_month.lines.first, money(1_020)
    assert_not_includes cleaner_month.lines.first, money(180)
    assert_equal "Upcoming accepted Host booking in this period: 1; planned cleaning expenses: #{money(40)}.",
                 host_upcoming.lines[1]
    assert_equal "Pending Host cleaning request in this period, awaiting a Cleaner response: 1; " \
                 "excluded from planned expenses.", host_upcoming.lines.last
    [500, 501, 502].each do |amount|
      assert_not_includes host_upcoming.lines.join, money(amount)
    end

    host_last_month = card(@host, "cleaning_expenses", timeframe: "last_month", now: now)
    assert_includes host_last_month.lines.first, money(75)
  end

  test "empty financial summaries are localized, identify the timeframe and reject the other role intent" do
    host_empty = card(@host, "cleaning_expenses", timeframe: "last_month", locale: :'pt-BR')
    cleaner_empty = card(@cleaner, "earnings", timeframe: "last_month", locale: :'pt-BR')

    assert_equal "Gastos de limpeza do Host no mês passado", host_empty.title
    assert_includes host_empty.lines.first, money(0)
    assert_includes host_empty.lines.first, "não confirmam pagamento"
    assert_includes cleaner_empty.title, "Cleaner"
    assert_includes cleaner_empty.title, "mês passado"
    assert_includes cleaner_empty.lines.first, "não confirmam pagamento"
    assert_equal "Não há pedidos para o Cleaner neste período aguardando sua resposta; " \
                 "nada foi incluído nos ganhos previstos.", cleaner_empty.lines.last
    assert_nil card(@host, "earnings")
    assert_nil card(@cleaner, "cleaning_expenses")
  end

  private

  def financial_booking(**attributes)
    booking = request_booking(host: attributes.fetch(:host), cleaner: attributes.fetch(:cleaner),
                              property: attributes.fetch(:property),
                              starts_at: @day + 16.hours, ends_at: @day + 18.hours)
    starts_at = attributes.fetch(:starts_at)
    booking.update_columns(
      starts_at: starts_at,
      ends_at: starts_at + 1.hour,
      price: attributes.fetch(:price),
      status: attributes.fetch(:status)
    )
    booking
  end

  def card(user, intent, timeframe: "upcoming", now: ScheduleClock.now, locale: :en)
    route = AssistantRouter::Route.new(intent: intent, timeframe: timeframe, date: nil, start_time: nil,
                                       end_time: nil, property: nil, selection: nil)
    AssistantDesk.new(user, now: now, locale: locale).card(route)
  end

  def money(amount)
    ActionController::Base.helpers.number_to_currency(amount)
  end
end
