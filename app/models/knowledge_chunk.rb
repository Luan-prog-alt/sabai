# O vetor de uma entrada da ajuda, para a busca semântica do assistente (pgvector).
# Guarda só conteúdo público do produto. Dado de usuário, booking, mensagem ou ticket nunca vira vetor.
class KnowledgeChunk < ApplicationRecord
  DIMENSIONS = 1536
  # Distância de cosseno máxima para uma entrada contar como resposta. Acima disso o assunto é outro.
  MAX_DISTANCE = 0.65

  has_neighbors :embedding, dimensions: DIMENSIONS

  validates :role, inclusion: { in: Faq::ROLES }
  validates :digest, :embedding_model, presence: true

  scope :of, ->(role, model) { where(role: role.to_s, embedding_model: model) }

  # As entradas mais próximas do vetor, só do perfil pedido. O perfil entra no WHERE da mesma
  # consulta que mede a distância: a ajuda de um perfil nunca é candidata para o outro.
  def self.nearest(role, model, vector, limit:)
    of(role, model).nearest_neighbors(:embedding, vector, distance: "cosine").first(limit)
                   .select { |chunk| chunk.neighbor_distance <= MAX_DISTANCE }
  end
end
