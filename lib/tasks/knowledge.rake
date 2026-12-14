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

  # Para a fase de release do deploy (Procfile): faz o mesmo que o reindex, mas nunca falha.
  # Sem chave, com a OpenAI fora do ar ou com qualquer erro, avisa e deixa o deploy seguir:
  # o assistente usa a busca por palavras até a próxima tentativa.
  desc "Atualiza os vetores da ajuda sem nunca interromper o deploy"
  task sync: :environment do
    result = EmbeddingClient.configured? ? KnowledgeIndex.rebuild! : nil
    if result
      puts "Vetores da ajuda: #{result[:added]} criados, #{result[:removed]} removidos."
    else
      puts "Vetores da ajuda não atualizados (sem chave ou sem resposta da OpenAI). O deploy segue."
    end
  rescue StandardError => e
    puts "Vetores da ajuda não atualizados (#{e.class}). O deploy segue."
  end
end
