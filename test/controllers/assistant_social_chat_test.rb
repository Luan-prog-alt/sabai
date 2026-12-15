require "test_helper"
require_relative "../support/booking_test_helpers"
require_relative "../support/embedding_test_helpers"

class AssistantSocialChatTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers
  include EmbeddingTestHelpers

  setup do
    @cleaner = create_user(:cleaner, "social-chat-cleaner@example.test", name: "Caio Cleaner")
    VisitorChatsController::RATE_STORE.clear
    HomeTwoController::RATE_STORE.clear
  end

  test "a short Cleaner greeting is personalized in the floating assistant without OpenAI" do
    stub_openai
    sign_in @cleaner
    post assistant_path, params: { assistant: { question: "oi!" } }, as: :turbo_stream

    assert_response :success
    assert_select "[data-assistant-outcome=social] p", text: "Olá, Caio! Como posso ajudar hoje?"
    assert_empty @openai_seen.values.flatten
  end

  test "social replies skip OpenAI and count toward the public limit" do
    stub_openai
    headers = { "Accept-Language" => "pt-BR" }
    get visitor_chat_path, headers: headers
    assert_select "label", text: "Sua pergunta"
    assert_select "input[type='submit'][value='Perguntar']"
    assert_select "#visitor_chat_remaining", text: "Restam 5 perguntas nesta conversa."

    ["oi!", "Thank you", "tchau", "hello", "ok"].each do |message|
      ask message, headers: headers, as: :turbo_stream
      assert_response :success
      assert_select "turbo-stream [data-assistant-outcome=social]"
    end

    assert_select "turbo-stream [data-assistant-outcome=social]", text: /Combinado/
    assert_select "turbo-stream #visitor_chat_invite", text: /Você usou as 5 perguntas/
    assert_empty @openai_seen.values.flatten
  end

  test "social replies preserve the public character policy and separate Home-2 limit" do
    stub_openai
    data = ask_home_two("oi!")
    assert_equal "social", data.fetch("status")
    assert_equal "Olá! O que você gostaria de saber sobre o Sabai?", data.fetch("reply")
    assert_equal 9, data.fetch("remaining")
    assert_equal "characters", ask_home_two("oi! 😊").fetch("status")
    assert_empty @openai_seen.values.flatten
  end

  private

  def ask(text, **)
    post visitor_chat_path, params: { visitor_chat: { question: text } }, **
  end

  def ask_home_two(text)
    post chat_home_two_path, params: { visitor_chat: { question: text } }, as: :json
    response.parsed_body
  end
end
