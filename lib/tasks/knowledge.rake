namespace :knowledge do
  desc "Gera os vetores da ajuda (config/faq.yml) para a busca semântica do assistente"
  task reindex: :environment do
    abort "OPENAI_API_KEY ausente: a busca semântica fica desligada e o assistente usa a busca por palavras." \
      unless EmbeddingClient.configured?

    result = KnowledgeIndex.rebuild!
    abort "A OpenAI não devolveu os vetores. Nada foi alterado." unless result

    puts "Vetores da ajuda: #{result[:added]} criados, #{result[:removed]} removidos, " \
         "#{KnowledgeChunk.count} no total (#{EmbeddingClient.model})."
  end
end
