require "test_helper"
require_relative "../support/booking_test_helpers"
require_relative "../support/area_test_helpers"
require_relative "../support/embedding_test_helpers"

# Mapa público da landing: só contagens por célula de ~1 km, do tipo que a conversa do chat indicou.
class VisitorMapTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers
  include AreaTestHelpers
  include EmbeddingTestHelpers

  PRIVATE_FRAGMENTS = ["Secret Street", "Keypad 4521", "Hidden Loft", "Marina Mapped", "@sabai.test", "137"].freeze

  setup do
    VisitorChatsController::RATE_STORE.clear
    @host = create_user(:host, "map-host-901@sabai.test", name: "Marina Mapped")
    @property = create_property(@host, name: "Hidden Loft", address: "Secret Street, 9",
                                       access_instructions: "Keypad 4521")
    place(@property, [-22.9721, -43.1853])
    @cleaners = Array.new(3) do |index|
      create_user(:cleaner, "map-cleaner-90#{index}@sabai.test", name: "Marina Mapped #{index}", active: false,
                                                                 price_per_cleaning: 137, neighborhoods: "Copacabana")
    end
    place(@cleaners[0], [-22.9713, -43.1871])
    place(@cleaners[1], [-22.9738, -43.1862])
    place(@cleaners[2], [-22.9512, -43.1841])
  end

  def map
    get map_visitor_chat_path(format: :json)
    assert_response :success
    response.parsed_body
  end

  test "a visitor gets counts per area, without names, ids or anything private" do
    pins = map["pins"]

    assert_equal [%w[coordinates count kind]], pins.map { |pin| pin.keys.sort }.uniq
    assert_includes pins, { "kind" => "cleaner", "coordinates" => [-43.19, -22.97], "count" => 2 }
    assert_includes pins, { "kind" => "cleaner", "coordinates" => [-43.18, -22.95], "count" => 1 }
    assert_includes pins, { "kind" => "host", "coordinates" => [-43.19, -22.97], "count" => 1 }
    PRIVATE_FRAGMENTS.each { |fragment| assert_not_includes response.body, fragment }
    assert_equal "no-store", response.headers["Cache-Control"]
  end

  test "coordinates are rounded to about one kilometer" do
    map["pins"].flat_map { |pin| pin["coordinates"] }.each do |degree|
      assert_equal degree, degree.round(MapPins::PUBLIC_DECIMALS)
    end
  end

  test "real accounts never reach the public map, even with a neighborhood point" do
    real_host = create_user(:host, "real-host@example.test")
    place(create_property(real_host, name: "Real Flat"), [-23.99, -46.26])
    place(create_user(:cleaner, "real-cleaner@example.test"), [-23.99, -46.26])
    # Os cleaners de demonstração em volta de um imóvel cadastrado à mão mostrariam o bairro dele.
    place(create_user(:cleaner, "nearby-77-1@sabai.test"), [-23.99, -46.26])
    place(create_user(:cleaner, "map-cleaner-5@other.test"), [-23.99, -46.26])
    place(create_user(:cleaner, "map-host-5@sabai.test"), [-23.99, -46.26])

    assert_empty(map["pins"].select { |pin| pin["coordinates"].last < -23.5 })
  end

  test "incomplete profiles and records without a full neighborhood point stay off the map" do
    @cleaners[0].update_columns(area_longitude: nil)
    @cleaners[1].update!(price_per_cleaning: 0)
    @cleaners[2].update!(area_coordinate_source: "geocoder")
    stray = create_property(@host, name: "No Point Flat")
    stray.update_columns(area_latitude: -22.9, area_longitude: -43.2, area_coordinate_source: nil)
    half = create_property(@host, name: "Half Point Flat")
    half.update_columns(area_latitude: -22.9, area_longitude: nil, area_coordinate_source: AreaLocated::DEMO_SOURCE)

    assert_equal [{ "kind" => "host", "coordinates" => [-43.19, -22.97], "count" => 1 }], map["pins"]
  end

  test "the pins follow what the chat conversation pointed to" do
    assert_equal %w[host cleaner], map["kinds"]

    post visitor_chat_path, params: { visitor_chat: { question: "I need a cleaner for my rental" } }
    assert_equal ["cleaner"], map["pins"].pluck("kind").uniq

    reset!
    post visitor_chat_path, params: { visitor_chat: { question: "sou diarista, como consigo trabalho?" } }
    assert_equal ["host"], map["pins"].pluck("kind").uniq
  end

  test "the profile comes from the chat session, never from the address" do
    get map_visitor_chat_path(format: :json, audience: "host", role: "admin", latitude: "-22.9", longitude: "-43.1")

    assert_equal %w[host cleaner], response.parsed_body["kinds"]
  end

  test "the chat answer tells the map which profile to show" do
    stub_visitor { [200, visitor_body("Hosts can request a cleaning.", audience: "host")] }
    post visitor_chat_path, params: { visitor_chat: { question: "I need a cleaner for my rental" } }, as: :turbo_stream

    assert_select "turbo-stream[action='replace'][target='visitor_map_signal'] template span[data-audience='host'][data-contextual-reply=true]"
    assert_equal ["cleaner"], map["pins"].pluck("kind").uniq
  end

  test "generic and blocked answers do not activate the demo map even with a remembered profile" do
    stub_visitor do
      [200, visitor_body("Sabai connects hosts and cleaners.", audience: "unknown")]
    end
    post visitor_chat_path, params: { visitor_chat: { question: "sou diarista, como consigo trabalho?" } }, as: :turbo_stream
    assert_select "#visitor_map_signal[data-audience=cleaner][data-contextual-reply=true]"
    assert_equal ["host"], map["pins"].pluck("kind").uniq

    ["What is Sabai?", "my phone is 11 98888-7777, call me"].each do |question|
      post visitor_chat_path, params: { visitor_chat: { question: question } }, as: :turbo_stream
      assert_select "#visitor_map_signal[data-audience=cleaner][data-contextual-reply=false]"
    end
  end

  test "the response has a ceiling of areas per kind" do
    (MapPins::PUBLIC_LIMIT + 5).times do |index|
      cleaner = create_user(:cleaner, "map-cleaner-#{1000 + index}@sabai.test", neighborhoods: "Centro")
      place(cleaner, [-10.0 - (index * 0.02), -50.0])
    end

    assert_equal MapPins::PUBLIC_LIMIT, map["pins"].pluck("kind").count("cleaner")
  end

  test "only JSON is served, someone with an account gets no pins and too many requests are refused" do
    get "/ask/map"
    assert_equal "application/json", response.media_type
    get "/ask/map.html"
    assert_response :not_found

    31.times { get map_visitor_chat_path(format: :json) }
    assert_response :too_many_requests

    VisitorChatsController::RATE_STORE.clear
    sign_in create_user(:host, "signed-in@example.test")
    get map_visitor_chat_path(format: :json)
    assert_response :forbidden
    assert_empty response.body
  end

  test "the page carries the map only when the map key is set, and never a position field" do
    original = ENV.to_h.slice("MAPBOX_PUBLIC_TOKEN", "MAPBOX_ACCESS_TOKEN")
    ENV.update("MAPBOX_PUBLIC_TOKEN" => nil, "MAPBOX_ACCESS_TOKEN" => nil)
    get visitor_chat_path
    assert_select "#ask-sabai-map", count: 0

    ENV["MAPBOX_PUBLIC_TOKEN"] = "pk.test-token"
    get visitor_chat_path
    assert_select "#ask-sabai-map[data-controller='visitor-map'][data-visitor-map-url-value='/ask/map']"
    assert_select "#visitor_map_signal[data-audience='']"
    assert_select "button[data-action='visitor-map#locate']", text: "Use my location"
    assert_select "input[name*=latitude], input[name*=longitude]", count: 0
  ensure
    ENV.update("MAPBOX_PUBLIC_TOKEN" => nil, "MAPBOX_ACCESS_TOKEN" => nil)
    ENV.update(original)
  end
end
