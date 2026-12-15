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

  def route_body(intent, **fields)
    route = { intent: intent, timeframe: "upcoming", date: nil, start_time: nil, end_time: nil, property: nil }
    chat_body(route.merge(fields).to_json)
  end

  # O bloco recebe o payload que iria para a OpenAI pedir vetores e devolve [status, corpo].
  # Devolve a lista dos payloads vistos, para o teste conferir o que sairia da aplicação.
  def stub_embeddings(&responder)
    stub_openai_call(:embeddings, responder)
  end

  # O mesmo para o pedido de redação. Sem este stub, a redação vem cortada e é descartada.
  def stub_chat(&responder)
    stub_openai_call(:writer, responder)
  end

  # O mesmo para o pedido de rota. Sem este stub, a rota vem sem forma e o assistente segue pela ajuda.
  def stub_router(&responder)
    stub_openai_call(:router, responder)
  end

  # O mesmo para o chat público da landing. Sem este stub, a resposta vem cortada e é descartada.
  def stub_visitor(&responder)
    stub_openai_call(:visitor, responder)
  end

  # O mesmo para a recomendação de cleaner. Sem este stub, a resposta vem cortada e vale o fallback.
  def stub_recommendation(&responder)
    stub_openai_call(:recommendation, responder)
  end

  def recommendation_body(cleaner_id, reason)
    chat_body({ cleaner_id: cleaner_id, reason: reason }.to_json)
  end

  def selection_body(status: "answered", sources: [1], **fields)
    chat_body({ answer_status: status, sources: sources, **fields }.to_json)
  end

  def visitor_body(status: "answered", sources: [1], audience: "unknown")
    selection_body(status: status, sources: sources, audience: audience)
  end

  def teardown
    @restore_openai&.call
    super
  end

  private

  def stub_openai_call(kind, responder)
    stub_openai
    @openai_responders[kind] = responder
    @openai_seen[kind]
  end

  def stub_openai
    return if @restore_openai

    @openai_seen = Hash.new { |seen, kind| seen[kind] = [] }
    @openai_responders = default_responders
    original = { key: ENV.fetch("OPENAI_API_KEY", nil), post: OpenaiClient.method(:post),
                 # Um modelo definido no .env local não muda o que os testes esperam.
                 models: %w[OPENAI_EMBEDDING_MODEL OPENAI_CHAT_MODEL].index_with { |name| ENV.delete(name) } }
    @restore_openai = -> { restore_openai(original) }
    ENV["OPENAI_API_KEY"] = "test-key"
    OpenaiClient.enabled = true
    seen = @openai_seen
    responders = @openai_responders
    OpenaiClient.define_singleton_method(:post) do |path, payload, _read_timeout|
      # A rota e a redação usam o mesmo caminho: a rota é a que pede resposta em JSON.
      kind = if path == EmbeddingClient::PATH then :embeddings
             elsif payload.dig(:response_format, :json_schema, :name) == "visitor_reply" then :visitor
             elsif payload.dig(:response_format, :json_schema, :name) == "help_selection" then :writer
             elsif payload.dig(:response_format, :json_schema, :name) == "cleaner_recommendation" then :recommendation
             else payload.key?(:response_format) ? :router : :writer
             end
      seen[kind] << payload
      responders.fetch(kind).call(payload)
    end
  end

  def default_responders
    cut = ->(_) { [200, chat_body("", finish_reason: "length")] }
    { embeddings: ->(_) { [500, "{}"] }, writer: cut, router: ->(_) { [200, chat_body("no route")] }, visitor: cut,
      recommendation: cut }
  end

  def restore_openai(original)
    OpenaiClient.define_singleton_method(:post, original[:post])
    OpenaiClient.singleton_class.send(:private, :post)
    OpenaiClient.enabled = false
    OpenaiClient.resume!
    VisitorBudget.reset!
    ENV["OPENAI_API_KEY"] = original[:key]
    original[:models].each { |name, value| ENV[name] = value }
    @restore_openai = nil
  end
end
