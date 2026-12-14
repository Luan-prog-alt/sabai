# Liga o cliente de embeddings com uma chave falsa e troca a chamada HTTP por um bloco.
# Nenhum teste fala com a OpenAI.
module EmbeddingTestHelpers
  def axis_vector(*axes)
    Array.new(KnowledgeChunk::DIMENSIONS, 0.0).tap { |values| axes.each { |axis| values[axis] = 1.0 } }
  end

  def embedding_body(vectors)
    { data: vectors.each_with_index.map { |vector, index| { index: index, embedding: vector } } }.to_json
  end

  # O bloco recebe o payload que iria para a OpenAI e devolve [status, corpo].
  # Devolve a lista dos payloads vistos, para o teste conferir o que sairia da aplicação.
  def stub_embeddings(&responder)
    seen = []
    original_key = ENV.fetch("OPENAI_API_KEY", nil)
    # Um modelo definido no .env local não muda o que os testes esperam.
    original_model = ENV.delete("OPENAI_EMBEDDING_MODEL")
    original_post = EmbeddingClient.method(:post)
    @restore_embeddings = lambda do
      EmbeddingClient.define_singleton_method(:post, original_post)
      EmbeddingClient.singleton_class.send(:private, :post)
      EmbeddingClient.enabled = false
      EmbeddingClient.resume!
      ENV["OPENAI_API_KEY"] = original_key
      ENV["OPENAI_EMBEDDING_MODEL"] = original_model
    end
    ENV["OPENAI_API_KEY"] = "test-key"
    EmbeddingClient.enabled = true
    EmbeddingClient.define_singleton_method(:post) do |payload|
      seen << payload
      responder.call(payload)
    end
    seen
  end

  def teardown
    @restore_embeddings&.call
    super
  end
end
