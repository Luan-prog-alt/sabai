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
      [200, { data: [{ index: 0, embedding: [0.1, 0.2] }] }.to_json],
      [200, { data: [{ index: 0, embedding: Array.new(1536, "x") }] }.to_json]
    ].each do |response|
      @restore_embeddings&.call
      stub_embeddings { response }

      assert_nil EmbeddingClient.embed(["question"]), response.first(2).inspect.first(60)
    end
  end

  test "a network failure gives nil and is reported without the text" do
    stub_embeddings { raise Net::ReadTimeout }
    reported = []
    subscriber = Object.new
    subscriber.define_singleton_method(:report) { |error, **details| reported << [error.class, details[:source]] }
    Rails.error.subscribe(subscriber)

    assert_nil EmbeddingClient.embed(["question"])
    assert_includes reported, [Net::ReadTimeout, "assistant.embedding"]
  ensure
    Rails.error.unsubscribe(subscriber)
  end

  test "nothing is sent for an empty list or for too many texts at once" do
    seen = stub_embeddings { [200, embedding_body([])] }

    assert_nil EmbeddingClient.embed([])
    assert_nil EmbeddingClient.embed(Array.new(EmbeddingClient::MAX_TEXTS + 1, "text"))
    assert_empty seen
  end
end
