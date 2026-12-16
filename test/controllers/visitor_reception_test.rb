require "test_helper"
require_relative "../support/embedding_test_helpers"

class VisitorReceptionTest < ActionDispatch::IntegrationTest
  include EmbeddingTestHelpers

  setup { VisitorChatsController::RATE_STORE.clear }

  test "terminology is answered in either language without an LLM call or signup pitch" do
    seen = stub_visitor { [200, visitor_body] }
    {
      "What is a Host?" => ["Host", :en],
      "O que é um Host?" => ["Host", :'pt-BR'],
      "What is a Cleaner?" => ["Cleaner", :en],
      "O que é um Cleaner?" => ["Cleaner", :'pt-BR'],
      "What is a turnover?" => ["turnover", :en],
      "O que é um turnover?" => ["turnover", :'pt-BR'],
      "What does Sabai mean?" => ["name", :en],
      "O que significa Sabai?" => ["name", :'pt-BR']
    }.each do |text, (key, locale)|
      question = VisitorQuestion.new(text)
      assert_equal locale, question.locale
      assert_equal I18n.t("sabai_chat.reception.#{key.downcase}", locale: locale), question.result.reply
      assert_nil question.result.audience
      refute question.result.signup
    end
    assert_empty seen
  end

  test "overview and cleaning discovery reuse the approved public answers without spending the LLM budget" do
    seen = stub_visitor { [200, visitor_body] }
    {
      "Como o Sabai funciona?" => ["What is Sabai?", nil, :'pt-BR'],
      "I'm looking for a cleaning professional" => ["How does Sabai work for hosts?", "host", :en],
      "Procuro vagas de limpeza" => ["How does Sabai work for cleaners?", "cleaner", :'pt-BR']
    }.each do |text, (title, audience, locale)|
      result = VisitorQuestion.new(text).result
      assert_equal PublicHelp.entries.find { |entry| entry.question == title }.answer_for(locale), result.reply
      audience ? assert_equal(audience, result.audience) : assert_nil(result.audience)
      refute result.signup
    end
    assert_empty seen
  end

  test "clear signup intent gives an early CTA in Turbo and HTML through the unified registration form" do
    seen = stub_visitor { [200, visitor_body] }

    ask "How can I become a Host?", as: :turbo_stream
    assert_response :success
    assert_select "turbo-stream[target=visitor_chat_messages] a[href='#{new_user_registration_path}']" \
                  "[data-turbo-frame='_top']",
                  text: "Sign up as a host"
    assert_select "turbo-stream #visitor_chat_remaining", text: /4 questions left/
    assert_select "#visitor_chat_invite", count: 0

    ask "Posso ser Cleaner?"
    assert_response :success
    assert_select "#visitor_chat_messages a[href='#{new_user_registration_path}']", text: "Cadastrar como Cleaner"
    assert_select "#visitor_chat_messages a[href*='role=']", count: 0
    assert_select "#visitor_chat_remaining", text: /3 questions left/

    ask "How do I sign up?"
    assert_select "#visitor_chat_messages a[href='#{new_user_registration_path}']", text: "Sign up"
    get new_user_registration_path
    assert_select "input[name='user[role]'][value=cleaner][checked]", count: 0
    assert_empty seen
  end

  test "the guard runs first and the final reply still counts toward the five question limit" do
    seen = stub_visitor { [200, visitor_body] }
    ask "I want to become a Cleaner. My phone is 11 98888-7777."
    assert_select "#visitor_chat_messages [data-assistant-outcome=blocked]"
    assert_select "#visitor_chat_messages a", count: 0
    assert_no_match(/98888/, response.body)

    3.times { ask "I need a cleaner for my rental" }
    ask "I want to become a Cleaner"
    assert_select "#visitor_chat_invite a[href='#{new_user_registration_path}']", text: "Sign up as a cleaner"
    assert_select "#visitor_chat_messages a", count: 0
    assert_select "form[action='#{visitor_chat_path}']", count: 0
    ask "What is a turnover?"
    assert_select "#visitor_chat_messages li", count: 0
    assert_empty seen
  end

  private

  def ask(text, **)
    post visitor_chat_path, params: { visitor_chat: { question: text } }, **
  end
end
