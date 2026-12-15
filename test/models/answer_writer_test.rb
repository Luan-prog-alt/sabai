require "test_helper"
require_relative "../support/embedding_test_helpers"

class AnswerWriterTest < ActiveSupport::TestCase
  include EmbeddingTestHelpers

  setup { @entries = Faq.for("host").first(2) }

  test "is silent in tests, without a key and without entries" do
    assert_nil AnswerWriter.write("how do I cancel?", @entries)

    seen = stub_chat { [200, chat_body("An answer.")] }
    assert_nil AnswerWriter.write("how do I cancel?", [])
    assert_empty seen
  end

  test "sends variants with retrieved sources first and can select supplemental sources" do
    extra = Faq.for("host").third
    seen = stub_chat { [200, selection_body(status: "partial", sources: [1, 3])] }

    selected = AnswerWriter.write("where can I find more cleaners?", @entries, supplemental: [extra])

    assert_equal :partial, selected.status
    assert_equal [@entries.first, extra], selected.entries
    assert_equal "gpt-5.4-mini", seen.sole[:model]
    system, user = seen.sole[:messages]
    assert_equal AnswerWriter::INSTRUCTIONS, system[:content]
    payload = JSON.parse(user[:content])
    assert_equal "where can I find more cleaners?", payload["question"]
    assert_equal %w[primary primary supplemental], payload["help"].pluck("priority")
    assert_includes payload["help"].first["variants"], "Como eu acho mais cleaners?"
  end

  test "rejects free text, unknown or repeated sources, extra fields and invalid statuses" do
    [
      chat_body("Sabai now processes payments."),
      selection_body(sources: [99]),
      selection_body(sources: [1, 1]),
      selection_body(sources: ["1"]),
      selection_body(sources: []),
      selection_body(status: "no_answer", sources: [1]),
      selection_body(status: "unknown"),
      selection_body(reply: "Call 21 99999-8888."),
      chat_body({ answer_status: "no_answer", sources: [] }.to_json, finish_reason: "length")
    ].each do |body|
      stub_chat { [200, body] }
      assert_nil AnswerWriter.write("how do I book?", @entries)
      assert_not OpenaiClient.paused?
    end
  end

  test "distinguishes insufficient help and out-of-scope questions from provider failure" do
    stub_chat { [200, selection_body(status: "no_answer", sources: [])] }
    assert_equal :no_answer, AnswerWriter.write("Does Sabai have an API?", @entries).status

    stub_chat { [200, selection_body(status: "outside", sources: [])] }
    assert_equal :outside, AnswerWriter.write("What is the capital of France?", @entries).status
    assert_not OpenaiClient.paused?
  end

  test "a broken response or a refused request gives nil without pausing anything" do
    broken = [[200, "{}"], [200, { choices: [{ message: { content: nil, refusal: "no" } }] }.to_json], [200, "[]"],
              [400, "{}"], [404, "{}"]]
    broken.each do |response|
      stub_chat { response }

      assert_nil AnswerWriter.write("how do I book?", @entries), response.last
      assert_not OpenaiClient.paused?
    end
  end

  test "a service failure pauses the writing but not the search by meaning" do
    seen = stub_chat { [429, "{}"] }
    stub_embeddings { [200, embedding_body([axis_vector(0)])] }

    2.times { assert_nil AnswerWriter.write("how do I book?", @entries) }

    assert_equal 1, seen.size
    assert OpenaiClient.paused?(AnswerWriter::PATH)
    assert_not OpenaiClient.paused?(EmbeddingClient::PATH)
    assert_equal [axis_vector(0)], EmbeddingClient.embed(["question"])
  end

  test "a discarded answer leaves only the reason in the log" do
    log = StringIO.new
    original_logger = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(log)
    stub_chat { [200, chat_body("Call 21 99999-8888 now", finish_reason: "length")] }
    AnswerWriter.write("my private question", @entries)
    stub_chat { [200, chat_body("Call the cleaner on 21 99999-8888.")] }
    AnswerWriter.write("my private question", @entries)

    assert_includes log.string, "assistant.openai failed: /v1/chat/completions invalid_selection"
    assert_no_match(/private question|99999/, log.string)
  ensure
    Rails.logger = original_logger
  end
end
