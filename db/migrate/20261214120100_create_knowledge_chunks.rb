# Um vetor por entrada da ajuda. Só conteúdo público do produto: o texto continua em config/faq.yml
# e aqui fica apenas a impressão digital da entrada, o perfil a que ela pertence e o vetor.
class CreateKnowledgeChunks < ActiveRecord::Migration[8.1]
  def change
    create_table :knowledge_chunks do |t|
      t.string :role, null: false
      t.string :digest, null: false
      t.string :embedding_model, null: false
      t.vector :embedding, limit: 1536, null: false
      t.timestamps
    end

    add_index :knowledge_chunks, %i[role embedding_model digest], unique: true,
                                                                  name: "index_knowledge_chunks_on_role_model_digest"
  end
end
