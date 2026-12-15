require "test_helper"
require_relative "../support/booking_test_helpers"

class AssistantTurnoverConflictsTest < ActiveSupport::TestCase
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "turnover-conflicts-host@example.test")
    @other_host = create_user(:host, "turnover-conflicts-other-host@example.test")
    @cleaner = create_user(:cleaner, "turnover-conflicts-cleaner@example.test")
    @other_cleaner = create_user(:cleaner, "turnover-conflicts-other-cleaner@example.test")
    [@cleaner, @other_cleaner].each { |cleaner| 7.times { |wday| create_availability(cleaner, wday) } }
    @studio = create_property(@host, name: "Copacabana Studio")
    @loft = create_property(@host, name: "Sunset Loft")
    @foreign = create_property(@other_host, name: "Other Host Villa")
  end

  test "uses calendar conflicts and excludes non-conflicts and other hosts" do
    tomorrow = ScheduleClock.today.tomorrow
    add_turnover(@studio, tomorrow, checkin_hour: 12)
    add_turnover(@loft, tomorrow, checkin_hour: 15)
    add_turnover(@foreign, tomorrow, checkin_hour: 12)
    @garden = create_property(@host, name: "Garden Home")
    add_turnover(@garden, tomorrow, checkin_hour: 15)
    cleaning = request_booking(host: @host, cleaner: @other_cleaner, property: @garden,
                               starts_at: tomorrow.in_time_zone + 10.hours, ends_at: tomorrow.in_time_zone + 12.hours)
    cleaning.accept!

    found = card(@host, timeframe: "tomorrow")

    assert_equal "Turnover conflicts for tomorrow", found.title
    assert_equal 2, found.lines.size
    assert_includes found.lines.first, "Copacabana Studio: checkout 11:00; next check-in"
    assert_includes found.lines.first, "1h available"
    assert_includes found.lines.first, "short by 1h 30min"
    assert_includes found.lines.first, "turnover window is shorter than required"
    short_window_advice = "No safe cleaning time can be prefilled for this turnover. " \
                          "Finding a Cleaner alone will not fix a short window; review the checkout and " \
                          "next check-in times."
    assert_includes found.lines.first, short_window_advice
    assert_includes found.lines.last, "Garden Home"
    assert_includes found.lines.last, "a scheduled cleaning conflicts with the safe window"
    assert_includes found.lines.last, "You can look for another available Cleaner for this window."
    assert_no_match(/Sunset Loft|Other Host Villa/, found.lines.join)
    assert_equal ["Find available Cleaners for Copacabana Studio", "Open calendar for Copacabana Studio",
                  "Find available Cleaners for Garden Home", "Open calendar for Garden Home"], found.links.map(&:first)
    booking_paths = Rails.application.routes.url_helpers
    studio_path = booking_paths.new_host_property_booking_path(@studio, cleaning_date: tomorrow, prefill: 1)
    garden_path = booking_paths.new_host_property_booking_path(@garden, cleaning_date: tomorrow,
                                                                        start_time: "11:00", end_time: "13:00",
                                                                        prefill: 1)
    calendar_path = Rails.application.routes.url_helpers.host_calendar_path(date: tomorrow)
    assert_equal [studio_path, calendar_path, garden_path, calendar_path], found.links.map(&:last)
    assert cleaning.accepted?
  end

  test "conflicts honor the requested timeframe" do
    today = ScheduleClock.today
    tomorrow = today.tomorrow
    add_turnover(@studio, today, checkin_hour: 12)
    add_turnover(@loft, tomorrow, checkin_hour: 12)
    now = ScheduleClock.now.beginning_of_day + 8.hours

    today_conflicts = card(@host, timeframe: "today", now: now)
    tomorrow_conflicts = card(@host, timeframe: "tomorrow", now: now)

    assert_equal 1, today_conflicts.lines.size
    assert_includes today_conflicts.lines.first, "Copacabana Studio"
    assert_equal 1, tomorrow_conflicts.lines.size
    assert_includes tomorrow_conflicts.lines.first, "Sunset Loft"
    assert_no_match(/Copacabana Studio/, tomorrow_conflicts.lines.join)
  end

  test "Portuguese conflicts use the localized check-in date and mention the timeframe" do
    tomorrow = ScheduleClock.today.tomorrow
    add_turnover(@studio, tomorrow, checkin_hour: 12)
    now = ScheduleClock.now.beginning_of_day + 8.hours

    found = card(@host, timeframe: "tomorrow", now: now, locale: :'pt-BR')

    assert_equal "Conflitos de turnover para amanhã", found.title
    assert_includes found.lines.first, "próximo check-in em #{tomorrow.strftime('%d/%m/%Y')}, 12:00"
    assert_includes found.lines.first, "faltam 1h 30min"
    assert_includes found.lines.first, "Não é possível preencher um horário seguro para esta troca."
    assert_includes found.lines.first, "Encontrar um profissional sozinho não corrige uma janela curta;"
    assert_equal "Encontrar profissionais disponíveis para Copacabana Studio", found.links.first.first
    empty = card(@host, timeframe: "next_week", now: now, locale: :'pt-BR')
    assert_equal ["Não há conflitos de turnover para a próxima semana."], empty.lines
  end

  private

  def card(user, timeframe:, now: ScheduleClock.now, locale: :en)
    route = AssistantRouter::Route.new(intent: "turnover_conflicts", timeframe: timeframe, date: nil, start_time: nil,
                                       end_time: nil, property: nil, selection: nil)
    AssistantDesk.new(user, now: now, locale: locale).card(route)
  end

  def add_turnover(property, checkout, checkin_hour:)
    day = checkout.in_time_zone
    property.reservations.create!(check_in_at: day - 1.day + 15.hours, check_out_at: day + 11.hours)
    property.reservations.create!(check_in_at: day + checkin_hour.hours, check_out_at: day + 2.days + 11.hours)
  end
end
