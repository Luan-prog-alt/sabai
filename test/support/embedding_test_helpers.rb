# Liga o cliente da OpenAI com uma chave falsa e troca a chamada HTTP por blocos.
# Nenhum teste fala com a OpenAI.
module EmbeddingTestHelpers
  def axis_vector(*axes)
    Array.new(KnowledgeChunk::DIMENSIONS, 0.0).tap { |values| axes.each { |axis| values[axis] = 1.0 } }
  end

  def embedding_body(vectors)
    { data: vectors.each_with_index.map { |vector, index| { index: index, embedding: vector } } }.to_json
  end

  def chat_body(text, finish_reason: "stop")
    { choices: [{ message: { role: "assistant", content: text }, finish_reason: finish_reason }] }.to_json
  end

  # O bloco recebe o payload que iria para a OpenAI pedir vetores e devolve [status, corpo].
  # Devolve a lista dos payloads vistos, para o teste conferir o que sairia da aplicação.
  def stub_embeddings(&responder)
    stub_openai
    @openai_responders[EmbeddingClient::PATH] = responder
    @openai_seen[EmbeddingClient::PATH]
  end

  # O mesmo para o pedido de redação. Sem este stub, a redação vem cortada e é descartada.
  def stub_chat(&responder)
    stub_openai
    @openai_responders[AnswerWriter::PATH] = responder
    @openai_seen[AnswerWriter::PATH]
  end

  def teardown
    @restore_openai&.call
    super
  end

  private

  def stub_openai
    return if @restore_openai

    @openai_seen = Hash.new { |seen, path| seen[path] = [] }
    @openai_responders = { EmbeddingClient::PATH => ->(_) { [500, "{}"] },
                           AnswerWriter::PATH => ->(_) { [200, chat_body("", finish_reason: "length")] } }
    original = { key: ENV.fetch("OPENAI_API_KEY", nil), post: OpenaiClient.method(:post),
                 # Um modelo definido no .env local não muda o que os testes esperam.
                 models: %w[OPENAI_EMBEDDING_MODEL OPENAI_CHAT_MODEL].index_with { |name| ENV.delete(name) } }
    @restore_openai = -> { restore_openai(original) }
    ENV["OPENAI_API_KEY"] = "test-key"
    OpenaiClient.enabled = true
    seen = @openai_seen
    responders = @openai_responders
    OpenaiClient.define_singleton_method(:post) do |path, payload, _read_timeout|
      seen[path] << payload
      responders.fetch(path).call(payload)
    end
  end

  def restore_openai(original)
    OpenaiClient.define_singleton_method(:post, original[:post])
    OpenaiClient.singleton_class.send(:private, :post)
    OpenaiClient.enabled = false
    OpenaiClient.resume!
    ENV["OPENAI_API_KEY"] = original[:key]
    original[:models].each { |name, value| ENV[name] = value }
    @restore_openai = nil
  end
end
