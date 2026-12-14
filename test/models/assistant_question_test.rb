require "test_helper"
require_relative "../support/booking_test_helpers"

class AssistantQuestionTest < ActiveSupport::TestCase
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "question-host@example.test")
    @cleaner = create_user(:cleaner, "question-cleaner@example.test")
  end

  test "answers from the help page of the person's own profile" do
    result = AssistantQuestion.new(@host, "como cancelo uma limpeza?").result

    assert_equal :answered, result.outcome
    assert_equal "Can I cancel a cleaning?", result.sources.first.question
    cleaner_result = AssistantQuestion.new(@cleaner, "posso cancelar?").result
    assert_equal "Can I cancel after accepting?", cleaner_result.sources.first.question
  end

  test "a subject outside the help page is not answered and suggests a ticket with the question" do
    question = AssistantQuestion.new(@host, "  qual a capital\u0000 da   França? ")

    assert_equal :no_match, question.result.outcome
    assert_empty question.result.sources
    assert_equal "Assistant: qual a capital da França?", question.ticket_subject
    assert_equal "qual a capital da França?", question.ticket_body
    assert_includes SupportTicket::CATEGORIES.keys, question.ticket_category
  end

  test "a question with personal data is blocked and never echoed into the ticket" do
    question = AssistantQuestion.new(@host, "qual o telefone do cleaner? o meu é 21 99999-8888")

    assert_equal :blocked, question.result.outcome
    assert_equal :phone, question.result.guard_reason
    assert_empty question.result.sources
    assert_equal "", question.ticket_subject
    assert_equal "", question.ticket_body
  end

  test "the suggested ticket category follows what the person wrote" do
    { "o app não abre no celular" => "failure", "I get an error when I open Cleanings" => "failure",
      "quero reclamar de um erro na cobrança" => "complaint", "the service was terrible" => "complaint",
      "seria bom ter um modo escuro" => "suggestion", "I have a suggestion" => "suggestion",
      "como cancelo uma limpeza?" => "question", "qual a capital da França?" => "question" }.each do |text, category|
      assert_equal category, AssistantQuestion.new(@host, text).ticket_category, text
    end
  end

  test "only text from hosts and cleaners is a question, and it is cut to the limit" do
    assert_not AssistantQuestion.new(@host, "oi").valid?
    assert_not AssistantQuestion.new(@host, ["how do I cancel"]).valid?
    assert_not AssistantQuestion.new(@host, { a: "how do I cancel" }).valid?
    assert_not AssistantQuestion.new(create_user(:admin, "question-admin@example.test"), "how do I cancel").valid?
    assert_equal AssistantQuestion::MAX_LENGTH, AssistantQuestion.new(@host, "a" * 2000).text.length
    assert_operator AssistantQuestion.new(@host, "cancel " * 100).ticket_subject.length, :<=, SupportTicket::SUBJECT_LENGTH
  end

  test "announces the outcome for monitoring, once and without the text" do
    events = []
    callback = ->(*, payload) { events << payload }
    ActiveSupport::Notifications.subscribed(callback, "answer.assistant") do
      question = AssistantQuestion.new(@host, "o código do portão é 4521")
      2.times { question.result }
    end

    assert_equal [{ role: "host", outcome: :blocked, guard_reason: :access_code, sources: 0 }], events
  end
end
