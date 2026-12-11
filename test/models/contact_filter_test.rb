require "test_helper"

class ContactFilterTest < ActiveSupport::TestCase
  BLOCKED = {
    link: ["see https://example.test/me", "my site is www.example.test", "look for maria-clean.com", "maria.com.br",
           "MARIA.COM", "wa.me/5521", "maria ponto com", "maria dot com"],
    handle: ["write to maria@example.test", "I am @maria_clean", "maria arroba example", "maria (at) example"],
    address: ["Rua das Flores, 120", "Av. Atlantica 1500 ap 302", "Avenida Paulista n 1000", "come to 221 Baker Street",
              "my CEP is 22070-002", "cep 22070002"],
    phone: ["call 21 99999-8888", "+55 (21) 9 9999 8888", "2 1 9 9 9 9 9 8 8 8 8", "21.99999.8888", "99999 8888",
            "3333-4444", "21/99999/8888", "21_99999_8888", "21*99999*8888", "21, 99999, 8888", "21 e 99999 e 8888",
            "21 9 nove nove nove nove 8888", "nove nove oito sete seis cinco quatro tres",
            "nine nine eight seven six five four three", "noventa e nove noventa e nove oitenta e oito"],
    app: ["add me on WhatsApp", "whats app", "me chama no zap", "me chama no whats", "send it by e-mail",
          "I am on Telegram", "my insta is mariaclean", "me acha no face"]
  }.freeze

  # Conversa comum de limpeza: datas, horários, valores, quantidades e frases com "rua" ou "street".
  ALLOWED = [
    "Hi! The guests leave at noon, so you can come any time after that.",
    "I will arrive at 10:30 on 15/12/2026 and need about 3 hours.",
    "See you on 2026-12-15 at 10", "I can come 15.12.2026", "dia 15-12-2026 às 10h", "I can do 10.30-14.30",
    "das 10:00 às 12:00 ou das 14:00 às 16:00", "dia 12/12 das 9h30 às 11h45",
    "The price of 150.00 is fine. There are 2 bedrooms and 1 bathroom.",
    "R$ 1.500,00 no total", "R$ 1.200 - 1.500", "R$150-200 (2-3 horas)",
    "Posso chegar às 9h? Levo meus produtos e termino antes das 12h.",
    "Please use the 3 towels on the 2nd shelf. Thanks.", "ap 302, 3rd floor, bloco 2",
    "Park on the street, there are 2 spots", "The street parking is free after 8", "road works until 5pm",
    "It is 10 minutes by road from me, see you at 9", "10 minutes from St Mary church",
    "A rua é tranquila, pode chegar às 8", "Tem feira na rua de manhã, chegue depois das 9",
    "Rua sem saída, 2 vagas", "A praça em frente tem 2 vagas", "A estrada está em obras, saia 30 min antes",
    "Tudo pronto.Com licença, já saí", "All set.Info on the table",
    "whats the plan?", "outlook for tomorrow is rain", "Wash the face towels separately",
    "see you @ noon", "2 towels @ R$ 10 each", "um dois três quatro cinco seis",
    "Tudo certo, até amanhã!"
  ].freeze

  BLOCKED.each do |reason, texts|
    texts.each do |text|
      test "blocks #{reason}: #{text}" do
        assert ContactFilter.reason_for(text), "expected #{text.inspect} to be blocked"
      end
    end
  end

  ALLOWED.each do |text|
    test "allows: #{text}" do
      assert_nil ContactFilter.reason_for(text)
    end
  end

  test "names the reason so the sender knows what to remove" do
    assert_equal :link, ContactFilter.reason_for("https://example.test")
    assert_equal :phone, ContactFilter.reason_for("21 99999-8888")
    assert_equal "phone numbers", ContactFilter.label_for(:phone)
  end

  test "sees through invisible characters, full-width digits and number emoji" do
    assert ContactFilter.reason_for("maria\u200B@example.test")
    assert ContactFilter.reason_for("２１９９９９９８８８８")
    assert ContactFilter.reason_for("21\u00AD99999\u00AD8888")
    assert ContactFilter.reason_for("wha\u00ADtsapp")
    assert ContactFilter.reason_for(%w[2 1 9 9 9 9 9 8 8 8 8].map { |digit| "#{digit}\uFE0F\u20E3" }.join)
  end

  test "long or broken input is handled quickly and without errors" do
    assert_nil ContactFilter.reason_for("abc\xFF".dup.force_encoding("UTF-8"))
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    ["9 " * 500, "rua #{'a ' * 498}", "um " * 333, "a.b" * 333].each { |text| ContactFilter.reason_for(text) }
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 1
  end

  test "blank text has nothing to block" do
    assert_nil ContactFilter.reason_for(nil)
    assert_nil ContactFilter.reason_for("")
  end
end
