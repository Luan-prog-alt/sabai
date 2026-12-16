require "test_helper"
require_relative "../support/booking_test_helpers"

class LocalesTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  test "defaults to English with pt-BR available and preserves brand and role terms" do
    assert_equal :en, I18n.default_locale
    assert_equal %i[en pt-BR], I18n.available_locales
    assert_equal "Host", I18n.t("roles.host", locale: :en)
    assert_equal "Host", I18n.t("roles.host", locale: :'pt-BR')
    assert_equal "Cleaner", I18n.t("roles.cleaner", locale: :en)
    assert_equal "Cleaner", I18n.t("roles.cleaner", locale: :'pt-BR')

    get root_path
    assert_response :success
    assert_select "html[lang='en']", count: 1
  end

  test "visitor can switch between pt-BR and en and preference persists across navigation" do
    patch locale_path, params: { locale: "pt-BR", return_to: new_user_session_path }
    assert_redirected_to new_user_session_path
    assert_response :see_other
    assert_equal "pt-BR", cookies[:locale]

    get new_user_session_path
    assert_response :success
    assert_select "html[lang='pt-BR']", count: 1

    get root_path
    assert_response :success
    assert_select "html[lang='pt-BR']", count: 1

    patch locale_path, params: { locale: "en", return_to: root_path }
    assert_redirected_to root_path
    assert_response :see_other
    assert_equal "en", cookies[:locale]

    get root_path
    assert_response :success
    assert_select "html[lang='en']", count: 1
  end

  test "selected language persists across login and logout in the same browser" do
    host = create_user(:host, "locale-host@example.test", password: "password123")

    patch locale_path, params: { locale: "pt-BR", return_to: new_user_session_path }
    assert_response :see_other

    post user_session_path, params: { user: { email: host.email, password: "password123" } }
    assert_redirected_to host_bookings_path
    follow_redirect!
    assert_response :success
    assert_select "html[lang='pt-BR']", count: 1

    delete destroy_user_session_path
    assert_redirected_to root_path
    follow_redirect!
    assert_response :success
    assert_select "html[lang='pt-BR']", count: 1
  end

  test "authenticated users preserve their current page via return_to or same-origin referer" do
    host = create_user(:host, "locale-host-nav@example.test")
    sign_in host

    patch locale_path, params: { locale: "pt-BR", return_to: "/host/bookings?filter=pending" }
    assert_redirected_to "/host/bookings?filter=pending"
    assert_response :see_other

    get "/host/bookings?filter=pending"
    assert_response :success
    assert_select "html[lang='pt-BR']", count: 1

    cleaner = create_user(:cleaner, "locale-cleaner-nav@example.test")
    sign_in cleaner

    patch locale_path,
          params: { locale: "en" },
          headers: { "HTTP_REFERER" => "http://www.example.com/cleaner/schedule?view=month" }
    assert_redirected_to "/cleaner/schedule?view=month"
    assert_response :see_other
  end

  test "invalid locales are ignored safely without corrupting an existing preference" do
    ["es", "pt", "fr", "", nil].each do |invalid_locale|
      patch locale_path, params: { locale: invalid_locale, return_to: root_path }
      assert_redirected_to root_path
      assert_response :see_other
    end

    get root_path
    assert_response :success
    assert_select "html[lang='en']", count: 1

    patch locale_path, params: { locale: "pt-BR", return_to: root_path }
    assert_equal "pt-BR", cookies[:locale]

    patch locale_path, params: { locale: "es", return_to: root_path }
    assert_response :see_other
    assert_equal "pt-BR", cookies[:locale]

    cookies[:locale] = "unsupported"
    get root_path
    assert_response :success
    assert_select "html[lang='en']", count: 1
  end

  test "unsafe return_to and cross-origin referer fall back safely without open redirect" do
    unsafe_targets = [
      "https://evil.example/phish",
      "//evil.example/phish",
      "/\\evil.example",
      "javascript:alert(1)",
      locale_path
    ]
    unsafe_targets.each do |target|
      patch locale_path,
            params: { locale: "pt-BR", return_to: target },
            headers: { "HTTP_REFERER" => "https://other.example/page" }
      assert_redirected_to root_path
      assert_response :see_other
    end

    host = create_user(:host, "locale-host-fallback@example.test")
    sign_in host
    patch locale_path, params: { locale: "en", return_to: "https://evil.example/phish" }
    assert_redirected_to host_bookings_path
    assert_response :see_other
  end

  test "SEO metadata and date formatting work properly when pt-BR is active" do
    patch locale_path, params: { locale: "pt-BR", return_to: root_path }
    get root_path

    assert_response :success
    assert_select "html[lang='pt-BR']", count: 1
    assert_select "title", text: "Sabai — Limpeza e Preparo entre Estadias para Aluguel por Temporada"
    assert_select "meta[property='og:image'][content*='og-image']"
    assert_select "meta[name='twitter:card'][content='summary_large_image']"

    assert_equal "10 de maio de 2030", I18n.l(Date.new(2030, 5, 10), format: :long, locale: :'pt-BR')
    assert_equal "May 10, 2030", I18n.l(Date.new(2030, 5, 10), format: :long, locale: :en)
    assert_equal :en, I18n.locale
  end

  test "language selector renders on landing and authentication pages with active state and return path" do
    get root_path
    assert_response :success
    assert_selector_state(active_locale: "en", return_to: root_path, scope: "header.sabai-home-nav")
    assert_selector_state(active_locale: "en", return_to: root_path, scope: "footer.sabai-home-footer")

    [visitor_chat_path, new_user_session_path, new_user_registration_path,
     new_user_password_path].each do |path|
      get path
      assert_response :success
      assert_selector_state(active_locale: "en", return_to: path)
    end

    patch locale_path, params: { locale: "pt-BR", return_to: new_user_session_path }
    follow_redirect!
    assert_response :success
    assert_selector_state(active_locale: "pt-BR", return_to: new_user_session_path)
  end

  test "language selector renders in Host and Cleaner workspaces and preserves query params across navigation" do
    host = create_user(:host, "locale-selector-host@example.test")
    sign_in host

    get host_bookings_path(filter: "pending")
    assert_response :success
    assert_select ".sabai-profile .sabai-locale-switcher.sabai-profile-locale", count: 1
    assert_select "#workspace-navigation .sabai-sidebar-locale .sabai-locale-switcher--inverse", count: 1
    assert_selector_state(active_locale: "en", return_to: "/host/bookings?filter=pending", scope: ".sabai-profile")

    patch locale_path, params: { locale: "pt-BR", return_to: "/host/bookings?filter=pending" }
    assert_redirected_to "/host/bookings?filter=pending"
    follow_redirect!
    assert_selector_state(active_locale: "pt-BR", return_to: "/host/bookings?filter=pending", scope: ".sabai-profile")

    get host_properties_path
    assert_response :success
    assert_select "html[lang='pt-BR']", count: 1
    assert_selector_state(active_locale: "pt-BR", return_to: host_properties_path, scope: ".sabai-profile")

    cleaner = create_user(:cleaner, "locale-selector-cleaner@example.test")
    sign_in cleaner

    get cleaner_bookings_path
    assert_response :success
    assert_select ".sabai-profile .sabai-locale-switcher.sabai-profile-locale", count: 1
    assert_select "#workspace-navigation .sabai-sidebar-locale .sabai-locale-switcher--inverse", count: 1
    assert_selector_state(active_locale: "pt-BR", return_to: cleaner_bookings_path, scope: ".sabai-profile")
  end

  private

  def assert_selector_state(active_locale:, return_to:, scope: nil)
    prefix = scope ? "#{scope} " : ""
    inactive_locale = active_locale == "en" ? "pt-BR" : "en"

    assert_select "#{prefix}.sabai-locale-switcher[role='group'][aria-label]", count: 1 do
      assert_select "form[action='#{locale_path}'][data-turbo='false']", count: 2
      assert_select "input[name='_method'][value='patch']", count: 2
      assert_select "input[name='return_to'][value='#{return_to}']", count: 2
      assert_select "button.is-active[aria-pressed='true'][lang='#{active_locale}']", count: 1
      assert_select "button[aria-pressed='false'][lang='#{inactive_locale}']:not(.is-active)", count: 1
    end
  end
end
