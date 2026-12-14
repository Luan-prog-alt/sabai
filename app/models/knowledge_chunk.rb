# O vetor de uma entrada da ajuda, para a busca semântica do assistente (pgvector).
# Guarda só conteúdo público do produto. Dado de usuário, booking, mensagem ou ticket nunca vira vetor.
class KnowledgeChunk < ApplicationRecord
  DIMENSIONS = 1536
  # Distância de cosseno máxima para uma entrada contar como resposta. Acima disso o assunto é outro.
  # Medido com text-embedding-3-small em 14/12/2026: perguntas da ajuda ficam entre 0,34 e 0,65
  # (as em português, mais longe, porque a ajuda está em inglês) e as de fora, de 0,72 para cima.
  MAX_DISTANCE = 0.65
  # A segunda e a terceira entradas só entram se estiverem perto da primeira. Sem isso, uma resposta
  # certa a 0,47 vinha acompanhada de duas sem relação a 0,62.
  MARGIN = 0.10
  # Até aqui a entrada mais próxima ainda é do mesmo assunto, mesmo sem responder: é uma lacuna da ajuda.
  # Além disso a pergunta é de fora (medido: de 0,72 para cima, quase todas acima de 0,80).
  RELATED_DISTANCE = 0.75

  has_neighbors :embedding, dimensions: DIMENSIONS

  validates :role, inclusion: { in: Faq::ROLES }
  validates :digest, :embedding_model, presence: true

  scope :of, ->(role, model) { where(role: role.to_s, embedding_model: model) }

  # As entradas mais próximas do vetor, só do perfil pedido. O perfil entra no WHERE da mesma
  # consulta que mede a distância: a ajuda de um perfil nunca é candidata para o outro.
  def self.nearest(role, model, vector, limit:)
    relevant(neighbors(role, model, vector, limit: limit))
  end

  # Os vizinhos em ordem de distância, sem corte.
  def self.neighbors(role, model, vector, limit:)
    of(role, model).nearest_neighbors(:embedding, vector, distance: "cosine").first(limit)
  end

  # Dos vizinhos, os que contam como resposta.
  def self.relevant(chunks)
    cutoff = [MAX_DISTANCE, chunks.first.neighbor_distance + MARGIN].min if chunks.any?
    chunks.select { |chunk| chunk.neighbor_distance <= cutoff }
  end

  def related?
    neighbor_distance <= RELATED_DISTANCE
  end
end
