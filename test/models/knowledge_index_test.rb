require "test_helper"
require_relative "../support/embedding_test_helpers"

class KnowledgeIndexTest < ActiveSupport::TestCase
  include EmbeddingTestHelpers

  # Cada texto ganha um eixo próprio, na ordem em que aparece: textos iguais recebem o mesmo vetor.
  def stub_embeddings_by_text
    @axes = {}
    stub_embeddings do |payload|
      [200, embedding_body(payload[:input].map { |text| axis_vector(@axes[text] ||= @axes.size) })]
    end
  end

  test "rebuild creates one vector per help entry of each profile and is idempotent" do
    seen = stub_embeddings_by_text

    result = KnowledgeIndex.rebuild!

    total = Faq.for("host").size + Faq.for("cleaner").size
    assert_equal({ added: total, removed: 0 }, result)
    assert_equal Faq.for("host").size, KnowledgeChunk.where(role: "host").count
    assert_equal({ added: 0, removed: 0 }, KnowledgeIndex.rebuild!)
    assert_equal 1, seen.size
  end

  test "only help text is sent, never anything about a user" do
    seen = stub_embeddings_by_text
    KnowledgeIndex.rebuild!

    sent = seen.flat_map { |payload| payload[:input] }
    help = Faq::ROLES.flat_map { |role| Faq.for(role).map { |entry| "#{entry.question}\n#{entry.answer}" } }
    assert_equal help.sort, sent.sort
    assert_equal %i[dimensions input model], seen.first.keys.sort
  end

  test "rebuild removes vectors of entries that left the file or came from another model" do
    stub_embeddings_by_text
    KnowledgeChunk.create!(role: "host", digest: "gone", embedding_model: EmbeddingClient.model,
                           embedding: axis_vector(0))
    KnowledgeChunk.create!(role: "host", digest: KnowledgeIndex.digest(Faq.for("host").first),
                           embedding_model: "old-model", embedding: axis_vector(0))

    result = KnowledgeIndex.rebuild!

    assert_equal 2, result[:removed]
    assert_not KnowledgeChunk.exists?(digest: "gone")
    assert_not KnowledgeChunk.exists?(embedding_model: "old-model")
  end

  test "rebuild changes nothing when the vectors do not come" do
    stub_embeddings { [500, "{}"] }
    KnowledgeChunk.create!(role: "host", digest: "gone", embedding_model: EmbeddingClient.model,
                           embedding: axis_vector(0))

    assert_nil KnowledgeIndex.rebuild!
    assert_equal %w[gone], KnowledgeChunk.pluck(:digest)
  end

  test "search finds the entry by its vector, only inside the profile" do
    stub_embeddings_by_text
    KnowledgeIndex.rebuild!
    entry = Faq.for("host").third
    @axes["what is that board thing?"] = @axes.fetch("#{entry.question}\n#{entry.answer}")

    assert_equal [entry], KnowledgeIndex.search("host", "what is that board thing?")
    assert_empty KnowledgeIndex.search("cleaner", "what is that board thing?")
  end

  test "an entry of the file still without a vector turns the meaning search off for that profile" do
    seen = stub_embeddings_by_text
    KnowledgeIndex.rebuild!
    seen.clear
    KnowledgeChunk.where(role: "host").first.destroy!

    assert_nil KnowledgeIndex.search("host", "how do I cancel?")
    assert_empty seen
    assert_not_nil KnowledgeIndex.search("cleaner", "how do I cancel?")
  end

  test "search is unavailable without a key, without vectors or when the embedding fails" do
    assert_nil KnowledgeIndex.search("host", "how do I cancel?")

    seen = stub_embeddings_by_text
    assert_nil KnowledgeIndex.search("host", "how do I cancel?")
    assert_empty seen

    KnowledgeIndex.rebuild!
    @restore_embeddings.call
    stub_embeddings { raise Net::OpenTimeout }
    assert_nil KnowledgeIndex.search("host", "how do I cancel?")
  end
end
