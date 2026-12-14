require "test_helper"

class PublicRegistrationTest < ActionDispatch::IntegrationTest
  test "landing and authentication pages use the text-only Sabai wordmark" do
    [root_path, new_user_session_path, new_user_registration_path].each do |path|
      get path

      assert_response :success
      brands = css_select("a.sabai-brand")
      assert_predicate brands, :any?
      assert_empty css_select("a.sabai-brand svg")
      assert_equal ["Sabai"], brands.map { |brand| brand.text.strip }.uniq
    end
  end

  test "registration links use one path and require an explicit public role choice" do
    get root_path
    assert_select "a[href=?]", new_user_registration_path, minimum: 1
    assert_select "a[href*='role=']", count: 0

    get new_user_registration_path
    assert_response :success
    fields = css_select("form [name]").pluck(:name).select { |name| name.start_with?("user[") }
    assert_equal %w[user[email] user[name] user[password] user[password_confirmation] user[role]], fields.uniq.sort
    assert_equal %w[host cleaner], css_select("form input[type=radio]").pluck(:value)
    assert_empty css_select("form input[type=radio][checked][value=cleaner]")
  end

  test "landing embeds the public chat and map with the existing privacy contract" do
    original = ENV.to_h.slice("MAPBOX_PUBLIC_TOKEN", "MAPBOX_ACCESS_TOKEN")
    ENV.update("MAPBOX_PUBLIC_TOKEN" => "pk.test-token", "MAPBOX_ACCESS_TOKEN" => nil)
    get root_path

    assert_response :success
    assert_select ".sabai-home-ask[data-controller=landing-chat]:not([data-chat-started])" do
      assert_select "h1#sabai-home-heading .sabai-home-intro-heading", text: "Find, plan and manage cleanings."
      assert_select "h1#sabai-home-heading .sabai-home-chat-heading", text: "Ask Sabai"
    end
    assert_select "#ask-sabai[aria-labelledby='sabai-home-heading']"
    assert_select "#visitor_chat_messages[aria-live='polite'][tabindex='0'][data-landing-chat-target=history]"
    assert_select ".sabai-home-ask .sabai-home-muted", text: /avoid personal details/
    assert_select "form[action='#{visitor_chat_path}'][method='post']" do
      assert_select "label[for='visitor_chat_question']", text: "Your question"
      assert_select "textarea#visitor_chat_question[name='visitor_chat[question]']"
      assert_select "#visitor_chat_remaining", text: /5 questions left/
    end
    assert_select ".sabai-home-map-stage svg.sabai-home-map[role=img]" do
      assert_select "text", text: "Example origin"
      assert_select "text", text: /\A[123]\z/, count: 3
    end
    assert_select ".sabai-home-map-label", text: "Illustrative route"
    assert_select "#ask-sabai-map[data-controller='visitor-map'][data-visitor-map-url-value='/ask/map'][data-visitor-map-defer-until-reply-value=true]"
    assert_select "#ask-sabai-map[data-map-state]", count: 0
    assert_select "#ask-sabai-map .sabai-map-legend li", text: "Demo areas, no live availability"
    assert_select "#visitor_map_signal[data-audience=''][data-contextual-reply=false]"
  ensure
    ENV.update("MAPBOX_PUBLIC_TOKEN" => nil, "MAPBOX_ACCESS_TOKEN" => nil)
    ENV.update(original)
  end

  test "landing audience actions, workflows and faq controls are accessible" do
    get root_path

    assert_response :success
    ["hosts", "cleaners"].each do |audience|
      assert_select "##{audience} a.sabai-home-cta[href=?]", new_user_registration_path, text: /Get started/
      assert_select "##{audience} img.sabai-home-image[alt]", count: 1
    end
    assert_select ".sabai-home-flow ol", count: 2
    assert_select ".sabai-home-flow li", count: 6
    assert_select ".sabai-home-faq summary .sabai-home-faq-indicator[aria-hidden=true]", count: 3
  end

  test "a manual role choice survives a validation error and professional fields are ignored at sign up" do
    attributes = { name: "New Cleaner", email: "signup@example.test", role: "cleaner",
                   password: "password", password_confirmation: "mismatch" }
    assert_no_difference("User.count") { post user_registration_path, params: { user: attributes } }
    assert_response :unprocessable_entity
    assert_equal ["cleaner"], css_select("form input[type=radio][checked]").pluck(:value)

    attributes.merge!(password_confirmation: "password", price_per_cleaning: 95, neighborhoods: "Centro", bio: "Bio")
    assert_difference("User.count") { post user_registration_path, params: { user: attributes } }
    assert_redirected_to cleaner_bookings_path
    cleaner = User.find_by!(email: attributes[:email])
    assert_predicate cleaner, :cleaner?
    assert_equal 0, cleaner.price_per_cleaning
    assert_nil cleaner.neighborhoods
    assert_nil cleaner.bio
  end

  test "registration rejects a missing or private role" do
    [nil, "admin"].each do |role|
      params = { email: "invalid-role-#{role}@example.test", name: "Person", password: "password",
                 password_confirmation: "password" }
      params[:role] = role if role
      assert_no_difference("User.count") { post user_registration_path, params: { user: params } }
      assert_response :unprocessable_entity
      assert_empty css_select("form input[type=radio][checked]")
    end
  end
end
