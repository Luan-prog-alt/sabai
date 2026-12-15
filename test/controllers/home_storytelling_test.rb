require "test_helper"

class HomeStorytellingTest < ActionDispatch::IntegrationTest
  setup { VisitorChatsController::RATE_STORE.clear }

  test "landing replaces the map with the approved seven-scene storytelling animation without duplicating sections" do
    get root_path

    assert_response :success
    assert_select ".sabai-home-hero", count: 1 do
    assert_select ".sabai-home-ask[data-controller~='landing-chat']", count: 1
      assert_select ".sabai-home-storytelling-stage[data-controller='home-storytelling']", count: 1 do
        assert_select "svg#sabai-banner.sabai-home-storytelling-svg[viewBox='0 0 1600 900'][role='img']", count: 1
        assert_select "#story-scene-phone", count: 1
        assert_select "#story-host-to-cleaner-bridge #story-bridge-arc", count: 1
        assert_select "#story-scene-cleaner-phone", count: 1
        assert_select "#story-scene-map #story-route-path", count: 1
        assert_select "#story-scene-cards", count: 1
        assert_select "#story-scene-puzzle", count: 1
        assert_select "#story-scene-brand", count: 1
      end
    end
    assert_select ".sabai-home-map-stage", count: 0
    assert_select "#ask-sabai-map", count: 0
    assert_select "#visitor_map_signal", count: 0
  end

  test "visitor chat on the landing page remains functional and independent of the storytelling banner" do
    get root_path
    assert_response :success
    assert_select ".sabai-home-ask[data-controller~='landing-chat'][data-controller~='visitor-mascot']", count: 1
    assert_select ".sabai-home-label svg[aria-hidden=true]", count: 1
    assert_select "#sabai-home-heading .sabai-home-chat-heading svg[aria-hidden=true]", count: 1
    assert_select "#visitor_chat_form form[action='#{visitor_chat_path}']"

    post visitor_chat_path,
         params: { visitor_chat: { question: "how does sabai work for hosts?" } },
         as: :turbo_stream

    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_select "turbo-stream[action='append'][target='visitor_chat_messages']"
    assert_select "turbo-stream[action='replace'][target='visitor_chat_form']"
    assert_select "turbo-stream[target='sabai-banner']", count: 0
  end

  test "the functional visitor map remains active on /ask when configured" do
    original = ENV.to_h.slice("MAPBOX_PUBLIC_TOKEN", "MAPBOX_ACCESS_TOKEN")
    ENV.update("MAPBOX_PUBLIC_TOKEN" => "pk.test-token", "MAPBOX_ACCESS_TOKEN" => nil)

    get visitor_chat_path
    assert_response :success
    assert_select "#ask-sabai-map[data-controller='visitor-map'][data-visitor-map-url-value='/ask/map']", count: 1
    assert_select "#visitor_map_signal", count: 1
    assert_select "#sabai-banner", count: 0
  ensure
    ENV.update("MAPBOX_PUBLIC_TOKEN" => nil, "MAPBOX_ACCESS_TOKEN" => nil)
    ENV.update(original)
  end

  test "landing audience cards use sabai-keys for hosts and preserve sabai-linens for cleaners" do
    get root_path

    assert_response :success
    assert_select "#hosts img.sabai-home-image-host[src*='sabai-keys'][alt*='keys']", count: 1
    assert_select "#hosts img[src*='sabai-linens']", count: 0
    assert_select "#cleaners img.sabai-home-image-cleaner[src*='sabai-linens']", count: 1
    assert_select "#cleaners img[src*='sabai-keys']", count: 0
    assert_select "img[src*='sabai-cleaning']", count: 0
  end
end
