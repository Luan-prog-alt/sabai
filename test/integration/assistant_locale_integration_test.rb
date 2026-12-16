require "test_helper"
require_relative "../support/booking_test_helpers"

class AssistantLocaleIntegrationTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  test "the public assistant honors the selector and answers in the question language" do
    VisitorChatsController::RATE_STORE.clear
    [
      [:en, "pt-BR", "O que é um Host?", :'pt-BR'],
      [:'pt-BR', "en", "What is a Host?", :en]
    ].each do |selected, browser, question, answer_locale|
      headers = { "Accept-Language" => browser }
      patch locale_path, params: { locale: selected.to_s, return_to: root_path }
      get root_path, headers: headers
      assert_response :success
      assert_select "html[lang=?] .sabai-home-ask[lang=?][data-landing-chat-questions-value]", selected, selected

      get visitor_chat_path, headers: headers
      assert_response :success
      assert_select "#ask-sabai[lang=?]", selected
      assert_select "header .sabai-locale-switcher", count: 1
      assert_select "header a[href=?]", new_user_registration_path,
                    text: I18n.t("sabai_chat.interface.signup", locale: selected)

      post visitor_chat_path, params: { visitor_chat: { question: question } }, headers: headers
      assert_response :success
      assert_select ".sabai-visitor-chat-reply .sabai-message-body",
                    text: I18n.t("sabai_chat.reception.host", locale: answer_locale)
      assert_select "#visitor_chat_form textarea[placeholder=?]",
                    I18n.t("sabai_chat.interface.visitor_placeholder", locale: selected)
    end
  end

  test "both authenticated assistant surfaces honor the selection and a floating reply follows the question" do
    sign_in create_user(:host, "integration-locale-host@example.test")
    headers = { "Accept-Language" => "pt-BR" }
    patch locale_path, params: { locale: "en", return_to: assistant_path }
    get assistant_path, headers: headers

    assert_response :success
    assert_select "main[data-chat-composer-mode-value=assistant][lang=en]"
    assert_select ".sabai-assistant-float[lang=en]"

    post assistant_path, params: { assistant: { question: "Oi" } }, headers: headers, as: :turbo_stream
    assert_response :success
    assert_select "[data-assistant-outcome=social] p", text: /Como posso ajudar hoje/
  end
end
