require "test_helper"

class PublicErrorPagesTest < ActionDispatch::IntegrationTest
  test "an unknown route serves the standalone mascot page with HTTP 404" do
    missing_path = "/missing-mas04-route"
    env_config = Rails.application.env_config
    detailed = env_config["action_dispatch.show_detailed_exceptions"]
    env_config["action_dispatch.show_detailed_exceptions"] = false
    get missing_path

    assert_response :not_found
    assert_equal "text/html", response.media_type
    assert_select "h1", text: "404 — A little lost?"
    assert_select ".mascot[data-state='confused'] svg[aria-hidden=true]"
    assert_select "a#home[href='/']", text: "Back to home"
    assert_not_includes response.body, missing_path
    assert_standalone response.body
  ensure
    env_config["action_dispatch.show_detailed_exceptions"] = detailed
  end

  test "an unexpected exception serves the standalone mascot page with HTTP 500 after a POST" do
    failed_app = ->(_env) { raise "private exception details" }
    exceptions = ActionDispatch::PublicExceptions.new(Rails.public_path)
    middleware = ActionDispatch::ShowExceptions.new(failed_app, exceptions)
    request = Rack::MockRequest.new(middleware)

    result = request.post("/failed-write?sample=example", "action_dispatch.show_exceptions" => :all)

    assert_equal 500, result.status
    assert_match(/text\/html/, result["content-type"])
    document = Nokogiri::HTML(result.body)
    assert_equal "500 — Something went wrong.", document.at_css("h1").text
    assert document.at_css(".mascot[data-state='worried'] svg[aria-hidden=true]")
    assert_equal "", document.at_css("a#retry")["href"]
    assert_equal "/", document.at_css("a#home")["href"]
    assert_empty document.css("button")
    assert_empty document.css("form")
    assert_not_includes result.body, "private exception details"
    assert_not_includes result.body, "sample=example"
    assert_standalone result.body
  end

  private

  def assert_standalone(body)
    document = Nokogiri::HTML(body)
    assert document.at_css("meta[name=viewport]")
    assert document.at_css("meta[name=robots][content*='noindex']")
    assert_empty document.css("script[src], link, img[src], svg use, iframe")
    assert_match(/prefers-reduced-motion: reduce/, document.at_css("style").text)
  end
end
