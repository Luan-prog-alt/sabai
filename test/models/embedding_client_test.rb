require "test_helper"
require_relative "../support/embedding_test_helpers"

class EmbeddingClientTest < ActiveSupport::TestCase
  include EmbeddingTestHelpers

  test "is off in tests and without a key, and then nothing is sent" do
    assert_not EmbeddingClient.configured?
    assert_nil EmbeddingClient.embed(["how do I cancel?"])

    seen = stub_embeddings { [200, embedding_body([axis_vector(0)])] }
    ENV["OPENAI_API_KEY"] = ""

    assert_not EmbeddingClient.configured?
    assert_nil EmbeddingClient.embed(["how do I cancel?"])
    assert_empty seen
  end

  test "returns one vector per text, in the order the texts were sent" do
    seen = stub_embeddings do
      body = { data: [{ index: 1, embedding: axis_vector(1) }, { index: 0, embedding: axis_vector(0) }] }
      [200, body.to_json]
    end

    vectors = EmbeddingClient.embed(%w[first second])

    assert_equal [axis_vector(0), axis_vector(1)], vectors
    assert_equal [{ model: "text-embedding-3-small", input: %w[first second], dimensions: 1536 }], seen
  end

  test "an error status, a broken body or a vector of the wrong size gives nil" do
    [
      [500, "{}"],
      [200, "not json"],
      [200, { data: [] }.to_json],
      [200, "[1]"],
      [200, { data: ["x"] }.to_json],
      [200, { data: [{ index: 0, embedding: [0.1, 0.2] }] }.to_json],
      [200, { data: [{ index: 0, embedding: Array.new(1536, "x") }] }.to_json]
    ].each do |response|
      OpenaiClient.resume!
      stub_embeddings { response }

      assert_nil EmbeddingClient.embed(["question"]), response.first(2).inspect.first(60)
    end
  end

  test "a failure gives nil and logs only the error class or the status, never the text" do
    log = StringIO.new
    original_logger = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(log)
    stub_embeddings { raise Net::ReadTimeout, "secret detail" }
    assert_nil EmbeddingClient.embed(["my private question"])

    OpenaiClient.resume!
    stub_embeddings { [401, { error: { message: "bad key sk-secret" } }.to_json] }
    assert_nil EmbeddingClient.embed(["my private question"])

    assert_includes log.string, "assistant.openai failed: /v1/embeddings Net::ReadTimeout"
    assert_includes log.string, "assistant.openai failed: /v1/embeddings status=401"
    assert_no_match(/private question|secret/, log.string)
  ensure
    Rails.logger = original_logger
  end

  test "after a failure the provider is left alone for a while, then tried again" do
    responses = [[500, "{}"], [200, embedding_body([axis_vector(0)])]]
    seen = stub_embeddings { responses.shift }

    assert_nil EmbeddingClient.embed(["question"])
    assert_predicate OpenaiClient, :paused?
    assert_nil EmbeddingClient.embed(["question"])
    assert_equal 1, seen.size

    OpenaiClient.resume!
    assert_equal [axis_vector(0)], EmbeddingClient.embed(["question"])
  end

  test "nothing is sent for an empty list or for too many texts at once" do
    seen = stub_embeddings { [200, embedding_body([])] }

    assert_nil EmbeddingClient.embed([])
    assert_nil EmbeddingClient.embed(Array.new(EmbeddingClient::MAX_TEXTS + 1, "text"))
    assert_empty seen
  end
end
