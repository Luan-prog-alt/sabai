require "test_helper"

class KnowledgeChunkTest < ActiveSupport::TestCase
  MODEL = "test-model".freeze

  # Um vetor que aponta para os eixos dados: iguais ficam a distância 0, sem eixo em comum a distância 1.
  # Com peso (eixo => valor), o vetor se afasta um pouco: { 0 => 1.0, 1 => 0.3 } fica a 0,04 do eixo 0.
  def vector(*axes, weights: {})
    Array.new(KnowledgeChunk::DIMENSIONS, 0.0).tap do |values|
      axes.each { |axis| values[axis] = 1.0 }
      weights.each { |axis, weight| values[axis] = weight }
    end
  end

  def chunk(role, digest, *axes, model: MODEL, weights: {})
    KnowledgeChunk.create!(role: role, digest: digest, embedding_model: model,
                           embedding: vector(*axes, weights: weights))
  end

  test "returns the closest entries first and drops the ones that are too far" do
    chunk("host", "exact", 0)
    chunk("host", "near", weights: { 0 => 1.0, 1 => 0.3 })
    chunk("host", "unrelated", 2)

    found = KnowledgeChunk.nearest("host", MODEL, vector(0), limit: 3)

    assert_equal %w[exact near], found.map(&:digest)
  end

  test "an entry under the limit but much farther than the best one is left out" do
    chunk("host", "exact", 0)
    chunk("host", "loosely-related", 0, 1)

    assert_equal %w[exact], KnowledgeChunk.nearest("host", MODEL, vector(0), limit: 3).map(&:digest)
    assert_equal %w[loosely-related], KnowledgeChunk.nearest("host", MODEL, vector(1), limit: 3).map(&:digest)
  end

  test "the help of one profile is never a candidate for the other" do
    chunk("cleaner", "cleaner-only", 0)

    assert_empty KnowledgeChunk.nearest("host", MODEL, vector(0), limit: 3)
    assert_equal %w[cleaner-only], KnowledgeChunk.nearest("cleaner", MODEL, vector(0), limit: 3).map(&:digest)
  end

  test "vectors from another embedding model are ignored" do
    chunk("host", "old", 0, model: "old-model")

    assert_empty KnowledgeChunk.nearest("host", MODEL, vector(0), limit: 3)
  end

  test "an unknown profile and a duplicate entry are rejected" do
    assert_not KnowledgeChunk.new(role: "admin", digest: "x", embedding_model: MODEL, embedding: vector(0)).valid?
    chunk("host", "same", 0)
    assert_raises(ActiveRecord::RecordNotUnique) { chunk("host", "same", 1) }
  end
end
