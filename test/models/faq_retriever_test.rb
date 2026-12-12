require "test_helper"

class FaqRetrieverTest < ActiveSupport::TestCase
  FOUND = {
    host: {
      "como cancelo uma limpeza?" => "Can I cancel a cleaning?",
      "Can I cancel?" => "Can I cancel a cleaning?",
      "como pago o cleaner?" => "How do I pay the cleaner?",
      "quando o cleaner vê meu endereço?" => "When does the cleaner see my address and access instructions?",
      "como avalio a limpeza" => "How do I review a cleaning?",
      "como falo com o cleaner" => "How do I talk to the cleaner?",
      "how do I get help from the team" => "How do I get help from the Sabai team?",
      "Como falo com o suporte?" => "How do I get help from the Sabai team?",
      "Como abro um chamado?" => "How do I get help from the Sabai team?",
      "How can I book a cleaner?" => "How do I request a cleaning?",
      "How do I rate the cleaner?" => "How do I review a cleaning?"
    },
    cleaner: {
      "como recebo meu pagamento?" => "How do I get paid?",
      "quando vejo o endereço?" => "When do I see the address and the access instructions?",
      "como defino minha disponibilidade" => "How do I set when I can work?",
      "posso cancelar depois de aceitar?" => "Can I cancel after accepting?",
      "como termino a limpeza" => "How do I finish a cleaning?",
      "what is find jobs" => "What is Find jobs?",
      "Quando recebo o repasse?" => "How do I get paid?",
      "When do I receive my money?" => "How do I get paid?"
    }
  }.freeze

  FOUND.each do |role, cases|
    cases.each do |query, question|
      test "#{role}: #{query}" do
        assert_equal question, FaqRetriever.search(role, query).first&.question
      end
    end
  end

  test "subjects outside the help page find nothing" do
    ["qual a capital da França?", "write me a poem about the sea", "bitcoin", "tell me a joke",
     "chatgpt is better than you", "pickup truck prices",
     "Terminal do aeroporto", "accessories for my phone", "apple pie recipe",
     "", "   ", "???", "limpeza"].each do |query|
      assert_empty FaqRetriever.search(:host, query), query
    end
  end

  test "each profile only retrieves its own help, and other roles get nothing" do
    host_questions = Faq.for(:host).map(&:question)
    found = FaqRetriever.search(:host, "address access instructions").map(&:question)
    assert_empty found - host_questions
    assert_not_includes FaqRetriever.search(:host, "how do I get paid").map(&:question), "How do I get paid?"
    assert_empty FaqRetriever.search(:admin, "cancel a cleaning")
    assert_empty FaqRetriever.search(nil, "cancel a cleaning")
  end

  test "returns at most the limit, best first" do
    found = FaqRetriever.search(:host, "cancel cleaning address messages review pay")
    assert_operator found.size, :<=, FaqRetriever::LIMIT
    assert_equal 1, FaqRetriever.search(:host, "cancel cleaning address messages review pay", limit: 1).size
  end
end
