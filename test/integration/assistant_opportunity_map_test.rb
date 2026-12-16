require "test_helper"
require_relative "../support/job_board_test_helpers"
require_relative "../support/area_test_helpers"

class AssistantOpportunityMapTest < ActionDispatch::IntegrationTest
  include JobBoardTestHelpers
  include AreaTestHelpers

  setup do
    travel_to Time.utc(2027, 2, 1, 7)
    setup_job_board
    use_public_token("pk.test-map-token")
  end

  teardown do
    ENV["MAPBOX_PUBLIC_TOKEN"] = @original_public_token
  end

  test "uses approved points, keeps unmapped opportunities in order and excludes other cleaners' bookings" do
    place(@property, COPACABANA)
    appointment = request_booking(host: @host, cleaner: @cleaner, property: @property,
                                  starts_at: @starts_at, ends_at: @starts_at + 2.hours)
    appointment.accept!
    unmapped_property = create_property(@host)
    unmapped_property.update_columns(area_latitude: 12.345678, area_longitude: 23.456789,
                                     area_coordinate_source: "exact")
    unmapped = create_job_post(property: unmapped_property, starts_at: @starts_at + 2.hours,
                               ends_at: @starts_at + 4.hours)
    mapped_property = create_property(
      @host,
      name: "Private Opportunity Name", address: "888 Hidden Street",
      access_instructions: "Secret entry code 6392", cleaning_duration_minutes: 90
    )
    place(mapped_property, [-22.98446, -43.22341])
    mapped = create_job_post(property: mapped_property, starts_at: @starts_at + 4.hours,
                             ends_at: @starts_at + 6.hours, suggested_price: 125)
    request_booking(host: @host, cleaner: @cleaner, property: @property,
                    starts_at: mapped.starts_at, ends_at: mapped.ends_at)
    elsewhere = create_property(@host, neighborhood: "Other Cleaner Only")
    place(elsewhere, [-22.91, -43.17])
    request_booking(host: @host, cleaner: @rival, property: elsewhere,
                    starts_at: @starts_at, ends_at: @starts_at + 2.hours).accept!

    sign_in @cleaner
    get cleaner_bookings_path
    assert_select "#workspace-assistant-panel details.sabai-assistant-privacy p",
                  text: /Applications, bookings and other actions must be reviewed and confirmed/, count: 1
    with_map_lookup(->(*) { flunk "The opportunity map must use approved stored points" }) do
      ask("What cleaning jobs fit my schedule on February 4?", floating: true)
    end
    assert_response :success
    assert_match(/no-store/, response.headers["Cache-Control"])
    assert_select "turbo-stream[action=append][target$='-messages'] template .sabai-opportunity-map"
    assert_select "p", text: /This shows only your own account|Sabai only accesses information/, count: 0
    assert_select ".sabai-opportunity-map p", text: "Travel times have not been verified."
    assert_equal [cleaner_booking_path(appointment), cleaner_job_path(unmapped), cleaner_job_path(mapped)],
                 css_select(".sabai-opportunity-map ol li a").pluck("href")

    assert_select ".sabai-opportunity-map ol li:nth-child(2)", text: /Location unavailable on the map/
    assert_select ".sabai-opportunity-map ol li:nth-child(3)", text: /90 minutes required.*125.00.*pending request/m
    map = css_select(".sabai-opportunity-map [data-property-map-initial-location-value]").sole
    payload = JSON.parse(map["data-property-map-initial-location-value"])
    assert_equal "approximate_neighborhood", payload["precision"]
    assert_equal [
      { "kind" => "appointment", "number" => 1, "coordinates" => COPACABANA.reverse,
        "label" => "1. Confirmed cleaning" },
      { "kind" => "opportunity", "number" => 3, "coordinates" => LEBLON.reverse,
        "label" => "3. Compatible opportunity" }
    ], payload.fetch("pins")
    ["Private Opportunity Name", "888 Hidden Street", "Secret entry code 6392", "12.345678", "23.456789",
     "43.22341", "Other Cleaner Only"].each { |private_value| refute_includes response.body, private_value }
  end

  test "renders the Portuguese list and notice when no coordinates are mapped" do
    job = create_job_post
    sign_in @cleaner
    ask("Que oportunidades de limpeza cabem na minha agenda em 4 de fevereiro?", locale: "pt-BR")

    assert_response :success
    assert_select "turbo-frame#assistant-conversation form p[id$='_privacy']",
                  text: /O Sabai acessa apenas informações que você tem autorização para visualizar/, count: 1
    assert_select "#assistant_answer p", text: /Você está vendo dados da sua conta|O Sabai acessa apenas/, count: 0
    assert_select ".sabai-opportunity-map p", text: "Os tempos de deslocamento não foram verificados."
    assert_select ".sabai-opportunity-map [data-controller='property-map']", count: 0
    assert_select ".sabai-opportunity-map ol li a[href=?]", cleaner_job_path(job), text: "Oportunidade compatível"
    assert_select ".sabai-opportunity-map time", text: @starts_at.strftime("%d/%m/%Y, %H:%M")
  end

  test "keeps the list when the public map token is unavailable" do
    ENV["MAPBOX_PUBLIC_TOKEN"] = "disabled-for-test"
    place(@property, COPACABANA)
    job = create_job_post
    sign_in @cleaner
    ask("When am I free on #{@starts_at.to_date.iso8601}?")

    assert_response :success
    assert_select ".sabai-opportunity-map [data-controller='property-map']", count: 0
    assert_select ".sabai-opportunity-map span", text: "Map unavailable. See the chronological list below."
    assert_select ".sabai-opportunity-map ol li a[href=?]", cleaner_job_path(job)
  end

  test "keeps the standalone page and unrelated replies free of maps" do
    place(@property, COPACABANA)
    create_job_post
    sign_in @cleaner
    get assistant_path
    assert_response :success
    assert_select ".sabai-opportunity-map", count: 0

    ask("Hi", floating: true)
    assert_response :success
    assert_select ".sabai-opportunity-map", count: 0
  end

  test "keeps the follow-up topic when changing the date and reports an empty match" do
    next_day = @starts_at.tomorrow
    create_availability(@cleaner, next_day.wday)
    place(@property, COPACABANA)
    job = create_job_post(starts_at: next_day, ends_at: next_day + 2.hours)
    sign_in @cleaner

    ask("Show me compatible opportunities on February 4", floating: true)
    assert_response :success
    assert_select "p", text: "There are no compatible cleaning opportunities for that period."
    assert_select ".sabai-opportunity-map", count: 0

    ask("And February 5?", floating: true)
    assert_response :success
    assert_select ".sabai-opportunity-map ol li a[href=?]", cleaner_job_path(job)
  end

  test "does not render opportunity data for hosts" do
    place(@property, COPACABANA)
    create_job_post
    sign_in @host
    get assistant_path

    assert_response :success
    assert_select ".sabai-opportunity-map", count: 0
  end

  private

  def ask(question, floating: false, locale: "en")
    post assistant_path, params: { assistant: { question: question, conversation_token: "a" * 24 } },
                         headers: { "Accept-Language" => locale }, as: (:turbo_stream if floating)
  end

  def use_public_token(token)
    @original_public_token = ENV.fetch("MAPBOX_PUBLIC_TOKEN", nil)
    ENV["MAPBOX_PUBLIC_TOKEN"] = token
  end
end
