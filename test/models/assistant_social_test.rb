require "test_helper"
require_relative "../support/booking_test_helpers"
require_relative "../support/embedding_test_helpers"

class AssistantSocialTest < ActiveSupport::TestCase
  include BookingTestHelpers
  include EmbeddingTestHelpers

  setup do
    @host = create_user(:host, "social-host@example.test")
    @cleaner = create_user(:cleaner, "social-cleaner@example.test")
  end

  test "only text from hosts and cleaners is a question, and it is cut to the limit" do
    assert AssistantQuestion.new(@host, "oi").valid?
    assert_not AssistantQuestion.new(@host, "xy").valid?
    assert_not AssistantQuestion.new(@host, ["how do I cancel"]).valid?
    assert_not AssistantQuestion.new(@host, { a: "how do I cancel" }).valid?
    assert_not AssistantQuestion.new(create_user(:admin, "question-admin@example.test"), "how do I cancel").valid?
    assert_equal AssistantQuestion::MAX_LENGTH, AssistantQuestion.new(@host, "a" * 2000).text.length
    assert_operator AssistantQuestion.new(@host, "cancel " * 100).ticket_subject.length, :<=, SupportTicket::SUBJECT_LENGTH
  end

  test "simple social messages use the user's language without contacting OpenAI" do
    stub_openai
    { "Oi!" => [:'pt-BR', "Olá, #{@cleaner.name}"], "Hi" => [:en, "Hi, #{@cleaner.name}"],
      "Obrigada!" => [:'pt-BR', "De nada!"], "Thank you!" => [:en, "You’re welcome!"],
      "Tchau!" => [:'pt-BR', "Até a próxima!"], "See you later" => [:en, "See you next time!"],
      "Tudo bem?" => [:'pt-BR', "Tudo bem por aqui"], "ok" => [:en, "Sounds good."] }.each do |text, (language, reply)|
      question = AssistantQuestion.new(@cleaner, text)
      assert question.valid?
      assert_equal language, question.locale
      assert_equal :social, question.result.outcome
      assert_includes question.result.reply, reply
      refute question.support?
    end

    question = AssistantQuestion.new(@cleaner, "ok", locale: :'pt-BR')
    assert_equal :'pt-BR', question.locale
    assert_includes question.result.reply, "Combinado"
    assert_empty @openai_seen.values.flatten
  end

  test "thanks and farewells combine in either language without contacting OpenAI" do
    stub_openai
    {
      "Thank you! Bye." => [:en, "You’re welcome! See you next time."],
      "Thanks, see you later." => [:en, "You’re welcome! See you next time."],
      "Obrigada, até amanhã!" => [:'pt-BR', "De nada! Até a próxima."],
      "Valeu, tchau!" => [:'pt-BR', "De nada! Até a próxima."]
    }.each do |text, (locale, reply)|
      question = AssistantQuestion.new(@cleaner, text, locale: locale == :en ? :'pt-BR' : :en)
      assert_equal locale, question.locale
      assert_equal :social, question.result.outcome
      assert_equal reply, question.result.reply
    end
    assert_empty @openai_seen.values.flatten
  end

  test "a greeting cannot swallow an operational question or bypass the guard" do
    seen = stub_router { [200, route_body("cleanings", timeframe: "tomorrow")] }
    question = AssistantQuestion.new(@cleaner, "Hi Sabai, thanks! What cleanings do I have tomorrow?")

    assert_equal :data, question.result.outcome
    assert_equal "Your cleanings tomorrow", question.result.card.title
    assert_equal 1, seen.size

    blocked = AssistantQuestion.new(@cleaner, "Oi! Meu telefone é 21 99999-8888")
    assert_equal :blocked, blocked.result.outcome
    assert_equal 1, seen.size
  end

  test "a question with personal data is blocked and never echoed into the ticket" do
    question = AssistantQuestion.new(@host, "Oi! Qual o telefone do cleaner? o meu é 21 99999-8888")

    assert_equal :blocked, question.result.outcome
    assert_equal :phone, question.result.guard_reason
    assert_empty question.result.sources
    assert_equal "", question.ticket_subject
    assert_equal "", question.ticket_body
  end

  test "a personalized greeting mentions only the Cleaner’s own actionable briefing" do
    other = create_user(:cleaner, "social-other-cleaner@example.test")
    property = create_property(@host, name: "Private Studio")
    start = ScheduleClock.today.tomorrow.in_time_zone + 10.hours
    [@cleaner, other].each do |cleaner|
      create_availability(cleaner, start.wday)
      request_booking(host: @host, cleaner: cleaner, property: property, starts_at: start, ends_at: start + 2.hours)
    end
    stub_openai

    reply = AssistantQuestion.new(@cleaner, "Oi!").result.reply
    assert_includes reply, "Há um item para revisar no seu resumo."
    assert_not_includes reply, property.name
    assert_not_includes reply, other.name
    assert_empty @openai_seen.values.flatten
  end
end
