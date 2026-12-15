require "test_helper"

class FaviconTest < ActionDispatch::IntegrationTest
  test "the main layout serves the favicon and preserves the typographic Sabai brand" do
    get root_path

    assert_response :success
    assert_select "head link[rel='icon'][href='/favicon.ico'][sizes='16x16 32x32']", 1
    assert_select "head link[rel='icon'][href='/icon-32.png'][type='image/png']", 1
    assert_select "head link[rel='icon'][href='/icon.svg'][sizes='any']", 1
    assert_select "head link[rel='apple-touch-icon'][href='/apple-touch-icon.png'][sizes='180x180']", 1
    assert_select "head link[rel='stylesheet'][href*='sabai_mascot']", 1
    assert_select "head link[rel='manifest']", 0
    assert_select "header a.sabai-brand", text: "Sabai"
    assert_select "header a.sabai-brand svg", 0
    assert_select "body .sabai-home-ask[data-controller~='visitor-mascot'] svg[data-sabai-mascot-blink][aria-hidden='true']", 2
  end
end
