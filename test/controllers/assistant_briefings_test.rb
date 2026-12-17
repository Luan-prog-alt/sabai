require "test_helper"
require_relative "../support/booking_test_helpers"
require_relative "../support/embedding_test_helpers"

class AssistantBriefingsTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers
  include EmbeddingTestHelpers

  test "workspace supplies one localized, current briefing without asking OpenAI" do
    host = create_user(:host, "workspace-briefing-host@example.test")
    cleaner = create_user(:cleaner, "workspace-briefing-cleaner@example.test")
    property = create_property(host, name: "Workspace Studio")
    start = ScheduleClock.today.tomorrow.in_time_zone + 10.hours
    create_availability(cleaner, start.wday)
    request = request_booking(host: host, cleaner: cleaner, property: property, starts_at: start,
                              ends_at: start + 2.hours)
    stub_openai
    sign_in cleaner

    get cleaner_bookings_path, headers: { "Accept-Language" => "pt-BR,pt;q=0.9,en;q=0.8" }
    assert_response :success
    assert_select "template[data-count='1'][data-label='1 atualização do Sabai'][data-turbo-temporary]", count: 1 do
      assert_select "section[lang='pt-BR'][aria-label='Seu resumo de Cleaner'] h3", text: "Olá, #{cleaner.name}"
      assert_select ".sabai-assistant-all-clear", count: 0
      assert_select "a[href='#{cleaner_booking_path(request)}']", text: "Revisar pedido"
    end
    assert_select "[data-assistant-panel-target='badge'][hidden]", count: 1
    assert_select "ol[data-assistant-panel-target='history'] li", count: 0
    assert_select ".sabai-assistant-float__suggestions", count: 0

    request.decline!(notify: false)
    get cleaner_bookings_path, headers: { "Accept-Language" => "pt-BR" }
    assert_select "template[data-count='0'] p", text: "Nada precisa da sua atenção agora."
    assert_select "template .sabai-assistant-float__intro .sabai-assistant-all-clear", text: "Tudo em dia!"
    assert_select "template ul[aria-label='Perguntas sugeridas'] button", count: 2
    assert_select "template button", text: "Como encontro vagas de limpeza?"
    assert_select "template a[href='#{cleaner_booking_path(request)}']", count: 0
    assert_empty @openai_seen.values.flatten
  end

  test "Host briefing renders distinct actions and passes the safe window into the booking form" do
    host = create_user(:host, "workspace-turnovers@example.test", name: "Helena Host")
    first = create_property(host, name: "Garden Cottage", cleaning_duration_minutes: 90)
    second = create_property(host, name: "Harbor Loft")
    sign_in host
    get host_bookings_path
    assert_select "template[data-count='0'] p", text: "Nothing needs your attention right now."
    assert_select "template .sabai-assistant-all-clear", text: "You're all caught up!" do
      assert_select "i.fa-circle-check[aria-hidden='true']"
    end
    assert_select "template ul[aria-label='Suggested questions'] button", count: 2
    assert_select "template button", text: "How do I request a cleaning?"

    day = ScheduleClock.today.tomorrow.in_time_zone
    [first, second].each do |property|
      property.reservations.create!(check_in_at: day - 1.day + 15.hours, check_out_at: day + 13.hours)
    end
    second.reservations.create!(check_in_at: day + 14.hours, check_out_at: day + 9.days)
    confirmed_property = create_property(host, name: "Confirmed Flat")
    cleaner = create_user(:cleaner, "briefing-confirmed@example.test")
    create_availability(cleaner, day.wday)
    request_booking(host: host, cleaner: cleaner, property: confirmed_property,
                    starts_at: day + 10.hours, ends_at: day + 12.hours).accept!(notify: false)

    get host_bookings_path
    assert_response :success
    assert_select "template[data-count='2'][data-severity='urgent']" do
      assert_select "h3", text: "Hi, Helena"
      assert_select "[data-severity='urgent'] h4", text: "Harbor Loft"
      assert_select ".sabai-assistant-float__intro details", count: 0
      assert_select "[data-severity='urgent'] meter[max][value][data-insufficient]", count: 1
      groups = css_select("details.sabai-assistant-briefing-group")
      assert_equal(%w[urgent pending info], groups.map { |group| group["data-severity"] })
      assert_select "details > summary > .sabai-assistant-chevron[aria-hidden='true']", count: 3
      assert_select "a[href='#{host_calendar_path(date: day.to_date)}']", text: "Review calendar"
      assert_select "[data-severity='pending'] h4", text: "Garden Cottage"
    end
    action = css_select("template a.sabai-assistant-briefing-action").find { |link| link.text == "Find a Cleaner" }
    assert action
    get action["href"]
    assert_select "input[name='cleaning_date'][value='#{day.to_date}']"
    assert_select "input[name='start_time'][value='13:00']"
    assert_select "input[name='end_time'][value='14:30']"
  end
end
