# Liga a ajuda (config/faq.yml) aos vetores guardados em knowledge_chunks.
# A fonte do texto continua sendo o arquivo: a tabela só guarda a impressão digital e o vetor de cada entrada.
class KnowledgeIndex
  LIMIT = 3

  # entries: as entradas que respondem. closest: a entrada mais próxima quando ela ainda é do mesmo
  # assunto, mesmo sem responder (para apontar onde a ajuda tem uma lacuna); nil se a pergunta é de fora.
  Lookup = Data.define(:entries, :closest)

  class << self
    # As entradas da ajuda do perfil mais próximas da pergunta, pelo sentido.
    def search(role, query, limit: LIMIT)
      lookup(role, query, limit: limit)&.entries
    end

    # nil quando a busca semântica não está disponível (sem chave, vetores faltando ou desatualizados,
    # falha da OpenAI ou do banco): quem chama segue pela busca por palavras.
    def lookup(role, query, limit: LIMIT)
      return nil unless EmbeddingClient.configured?

      model = EmbeddingClient.model
      by_digest = Faq.for(role).index_by { |entry| digest(entry) }
      # Entrada nova ou alterada no arquivo ainda sem vetor: a busca semântica não a acharia.
      # Até o próximo knowledge:reindex, a busca por palavras responde, que lê sempre o arquivo atual.
      return nil unless up_to_date?(role, model, by_digest.keys)

      vector = EmbeddingClient.embed([query])&.first
      return nil unless vector

      neighbors = KnowledgeChunk.neighbors(role, model, vector, limit: limit)
      Lookup.new(entries: KnowledgeChunk.relevant(neighbors).filter_map { |chunk| by_digest[chunk.digest] },
                 closest: (by_digest[neighbors.first.digest] if neighbors.first&.related?))
    rescue StandardError => e
      # Só a classe: a mensagem de um erro de banco pode trazer a consulta.
      Rails.logger.warn("assistant.knowledge failed: #{e.class.name}")
      nil
    end

    # Deixa a tabela igual ao arquivo: cria o vetor das entradas novas ou alteradas e apaga o das que saíram.
    # Só chama a OpenAI para o que falta. Devolve { added:, removed: }, ou nil se os vetores não vieram.
    def rebuild!
      model = EmbeddingClient.model
      wanted = Faq::ROLES.flat_map { |role| Faq.for(role).map { |entry| [role, digest(entry), entry] } }
      stored = KnowledgeChunk.where(embedding_model: model).pluck(:role, :digest).to_set
      missing = wanted.reject { |role, digest, _| stored.include?([role, digest]) }
      vectors = missing.empty? ? [] : embed_all(missing.map { |_, _, entry| text(entry) })
      return nil unless vectors

      KnowledgeChunk.transaction do
        missing.zip(vectors).each do |(role, digest, _), vector|
          KnowledgeChunk.create!(role: role, digest: digest, embedding_model: model, embedding: vector)
        end
        { added: missing.size, removed: remove_stale(model, wanted) }
      end
    end

    def digest(entry)
      Digest::SHA256.hexdigest(text(entry))
    end

    # Os perfis em que a busca pelo sentido está desligada porque os vetores não batem com o arquivo.
    # Vazio sem a chave: aí a busca por palavras é o esperado, não um problema.
    def stale_roles
      return [] unless EmbeddingClient.configured?

      model = EmbeddingClient.model
      Faq::ROLES.reject { |role| up_to_date?(role, model, Faq.for(role).map { |entry| digest(entry) }) }
    end

    # O que vira vetor: a pergunta, as outras formas de perguntar e a resposta.
    def text(entry)
      [entry.question, *entry.also_asked, entry.answer].join("\n")
    end

    private

    def up_to_date?(role, model, digests)
      digests.any? && KnowledgeChunk.of(role, model).pluck(:digest).sort == digests.sort
    end

    def embed_all(texts)
      texts.each_slice(EmbeddingClient::MAX_TEXTS).flat_map do |slice|
        EmbeddingClient.embed(slice) || (return nil)
      end
    end

    # Sai o que não está mais no arquivo e o que foi gerado por outro modelo de embedding.
    def remove_stale(model, wanted)
      keep = wanted.to_set { |role, digest, _| [role, digest] }
      stale = KnowledgeChunk.pluck(:id, :role, :digest, :embedding_model).reject do |_, role, digest, chunk_model|
        chunk_model == model && keep.include?([role, digest])
      end
      KnowledgeChunk.where(id: stale.map(&:first)).delete_all
    end
  end
end
