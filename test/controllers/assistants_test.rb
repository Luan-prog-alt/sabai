require "test_helper"
require_relative "../support/booking_test_helpers"
require_relative "../support/embedding_test_helpers"

# Assistente de ajuda: responde só com a ajuda do perfil, não repete dado pessoal e sugere um ticket.
class AssistantsTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers
  include EmbeddingTestHelpers

  setup do
    @host = create_user(:host, "assistant-host@example.test", name: "Helena Host")
    @cleaner = create_user(:cleaner, "assistant-cleaner@example.test", name: "Caio Cleaner")
  end

  test "visitors are sent to sign in and admins are turned away" do
    get assistant_path
    assert_redirected_to new_user_session_path
    post assistant_path, params: { assistant: { question: "how do I cancel?" } }
    assert_redirected_to new_user_session_path

    sign_in create_user(:admin, "assistant-admin@example.test")
    get assistant_path
    assert_redirected_to root_path
    post assistant_path, params: { assistant: { question: "how do I cancel?" } }
    assert_redirected_to root_path
  end

  test "the help page links to the assistant, and the assistant shows the form" do
    sign_in @host
    get support_tickets_path
    assert_select "a[href='#{assistant_path}']", text: "Ask the assistant"

    get assistant_path
    assert_response :success
    assert_select "main a[href='#{support_tickets_path}']", text: "Help & Support"
    assert_select "main h1 svg[data-sabai-mascot-blink]", count: 1
    assert_select "turbo-frame#assistant-conversation form[action='#{assistant_path}'][method=post][data-turbo=true] textarea[name='assistant[question]'][maxlength='500'][data-chat-composer-target=field]"
    assert_select "main .sabai-chat-loading[role=status]", text: /Sabai is thinking/
    assert_select "turbo-frame#assistant-conversation form[data-turbo-stream]", count: 0
    assert_select "#assistant_answer", count: 0
  end

  test "the workspace mounts a single panel outside the scroll area for host and cleaner" do
    { @host => host_bookings_path, @cleaner => cleaner_bookings_path }.each do |account, path|
      sign_in account
      get path
      assert_response :success
      assert_select ".sabai-workspace-persistent > [data-controller~='assistant-panel']", count: 1
      assert_select ".sabai-workspace-content #workspace-assistant-panel", count: 0
      assert_select "button.sabai-assistant-float__launcher[aria-label='Ask Sabai'] svg path[fill='#fff']"
      assert_select "#workspace-assistant-title svg[aria-hidden=true]", count: 1
      sign_out account
    end

    get root_path
    assert_select "#workspace-assistant-panel", count: 0

    sign_in create_user(:admin, "assistant-panel-admin@example.test")
    get admin_root_path
    assert_select "#workspace-assistant-panel", count: 0
  end

  test "the floating panel receives the existing action card as a Turbo Stream without creating a booking" do
    sign_in @host
    get host_bookings_path
    panel_id = css_select("[data-controller~='assistant-panel']").first["id"]
    property = create_property(@host, name: "Panel Loft")
    stub_router { [200, route_body("request_cleaning", property: property.name)] }

    assert_no_difference -> { Booking.count } do
      post assistant_path, params: { assistant: { question: "Request a cleaning for Panel Loft" } }, as: :turbo_stream
    end

    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_match(/no-store/, response.headers["Cache-Control"])
    assert_select "turbo-stream[action=append][target='#{panel_id}-messages'] template" do
      assert_select "[data-assistant-outcome=data]", count: 1
      assert_select "svg[aria-hidden=true]", count: 1
      assert_select "svg[data-controller]", count: 0
      assert_select "a[href='#{new_host_property_booking_path(property)}']", text: "Choose a cleaner for Panel Loft"
    end
  end

  test "the floating panel does not echo blocked questions and updates the notice on invalid input" do
    sign_in @cleaner
    post assistant_path, params: { assistant: { question: "Call me at 11 98888-7777" } }, as: :turbo_stream
    assert_response :success
    assert_select "turbo-stream[action=append][target$='-messages']", text: /I can't help with/
    assert_select "turbo-stream [data-assistant-outcome=blocked]", count: 1
    assert_not_includes response.body, "98888-7777"

    post assistant_path, params: { assistant: { question: "My phone is 11 98888-7777" } }
    assert_response :success
    assert_select "#assistant_messages", count: 0
    assert_select "#assistant_answer [data-assistant-outcome=blocked]", count: 1
    assert_not_includes response.body, "98888-7777"

    post assistant_path, params: { assistant: { question: "?" } }, as: :turbo_stream
    assert_response :unprocessable_entity
    assert_select "turbo-stream[action=update][target$='-notice']", text: /Type at least/
    assert_select "turbo-stream [data-assistant-outcome=invalid]", count: 1
    assert_select "turbo-stream[action=append]", count: 0
  end

  test "the panel key is stable across workspace pages and changes for each QA session" do
    sign_in @host
    get host_bookings_path
    host_panel = css_select("[data-controller~='assistant-panel'][data-turbo-permanent]").first["id"]
    assert_select "meta[name='turbo-cache-control'][content='no-cache']"
    get faq_path
    assert_select "##{host_panel}"

    delete destroy_user_session_path
    follow_redirect!
    assert_select "[data-controller~='assistant-panel']", count: 0
    sign_in @host
    get host_bookings_path
    assert_select "##{host_panel}", count: 0
    sign_out @host

    sign_in @cleaner
    get cleaner_bookings_path
    assert_select "##{host_panel}", count: 0
    sign_out @cleaner

    sign_in create_user(:admin, "assistant-qa-admin@example.test")
    qa_keys = 2.times.map do
      post admin_impersonation_path, params: { impersonation: { email: @host.email } }
      follow_redirect!
      assert_select "##{host_panel}", count: 0
      key = css_select("[data-controller~='assistant-panel'][data-turbo-permanent]").first["id"]
      delete impersonation_path
      follow_redirect!
      assert_select "[data-controller~='assistant-panel']", count: 0
      key
    end
    assert_equal 2, qa_keys.uniq.size
  end

  test "the sixth panel submission is limited in place and HTML retains its redirect" do
    cache = AssistantsController.cache_store
    memory = ActiveSupport::Cache::MemoryStore.new
    cache.define_singleton_method(:increment) { |key, amount, **options| memory.increment(key, amount, **options) }
    sign_in @host
    path = assistant_path
    params = { assistant: { question: "How do I cancel a cleaning?" } }
    5.times do
      post path, params: params, as: :turbo_stream
      assert_response :success
    end

    post path, params: params, as: :turbo_stream
    assert_response :too_many_requests
    assert_match(/no-store/, response.headers["Cache-Control"])
    assert_select "turbo-stream[action=update][target$='-notice'] [role=alert]", text: /Try again in a minute/
    assert_select "turbo-stream [data-assistant-outcome=rate_limited]", count: 1
    assert_select "turbo-stream[action=append]", count: 0

    post path, params: params
    assert_redirected_to path
  ensure
    cache.singleton_class.remove_method(:increment)
  end

  test "a question about the account shows only the person's own cleanings, without private fields" do
    cleaner = create_user(:cleaner, "assistant-data-cleaner@example.test", name: "Dora Cleaner")
    7.times { |wday| create_availability(cleaner, wday) }
    day = ScheduleClock.now.beginning_of_day + 3.days
    mine = create_property(@host, name: "Sunset <Loft>", address: "12 Secret Street", notes: "Mind the cat",
                                  access_instructions: "Gate code 4521")
    other_host = create_user(:host, "assistant-other-host@example.test")
    theirs = create_property(other_host, name: "Other Host Villa")
    booking = request_booking(host: @host, cleaner: cleaner, property: mine, starts_at: day + 10.hours,
                              ends_at: day + 12.hours)
    foreign = request_booking(host: other_host, cleaner: cleaner, property: theirs, starts_at: day + 14.hours,
                              ends_at: day + 16.hours)
    sign_in @host
    stub_router { [200, route_body("cleanings")] }

    post assistant_path, params: { assistant: { question: "what cleanings do I have coming up?" } }

    assert_response :success
    assert_select "#assistant_answer h2", text: "Your cleanings coming up"
    assert_select "#assistant_answer a.sabai-booking-row[href='#{host_booking_path(booking)}'] strong",
                  text: "Sunset <Loft>"
    assert_select "#assistant_answer a[href='#{host_booking_path(foreign)}']", count: 0
    assert_no_match(/Secret Street|4521|Mind the cat|Other Host Villa/, response.body)
    assert_match(/no-store/, response.headers["Cache-Control"])
  end

  test "asking to schedule changes nothing: it links to the existing page, where the host confirms" do
    property = create_property(@host, name: "Sunset Loft")
    day = (ScheduleClock.today + 4).iso8601
    sign_in @host
    stub_router { [200, route_body("request_cleaning", date: day, start_time: "10:00", property: "Sunset Loft")] }

    assert_no_difference [-> { Booking.count }, -> { JobPost.count }] do
      post assistant_path, params: { assistant: { question: "agende uma limpeza no Sunset Loft às 10h" } }
    end

    path = new_host_property_booking_path(property, cleaning_date: day, end_time: "12:00", start_time: "10:00")
    assert_select "#assistant_answer a[href='#{path}']", text: "Escolher um profissional para Sunset Loft"
    assert_select "#assistant_answer p", text: /confirme o pedido nessa tela/
    get path
    assert_response :success
  end

  test "a cleaner asking for a host action gets the help page, not the host's screens" do
    sign_in @cleaner
    stub_router { [200, route_body("request_cleaning")] }

    post assistant_path, params: { assistant: { question: "can I cancel after accepting?" } }

    assert_select "#assistant_answer a[href*='/host/']", count: 0
    assert_select "#assistant_answer details summary", text: "Can I cancel after accepting?"
  end

  test "a selected answer shows the approved passage and its source without a support offer" do
    sign_in @host
    stub_chat { [200, selection_body] }

    post assistant_path, params: { assistant: { question: "can I cancel a cleaning?" } }

    assert_response :success
    assert_select "#assistant_messages .sabai-message-own", text: "can I cancel a cleaning?"
    assert_select "#assistant_answer p[role=status]", text: /up to 4 hours before the start time/
    assert_select "#assistant_answer [data-assistant-outcome=answered]", count: 1
    assert_select "#assistant_answer b", count: 0
    assert_select "#assistant_answer p", text: /Based on the Sabai help entries below/
    assert_select "form[action='#{support_tickets_path}']", count: 0
    assert_select "#assistant_answer details summary", text: "Can I cancel a cleaning?"
  end

  test "the form says the question goes to the AI provider only when that is true" do
    sign_in @host
    get assistant_path
    assert_select "main form p", text: /not saved/
    assert_select "main form p", text: /AI provider/, count: 0

    stub_embeddings { [500, "{}"] }
    get assistant_path
    assert_select "main form p", text: /sent to our AI provider/
  end

  test "each profile is answered from its own help page" do
    sign_in @host
    post assistant_path, params: { assistant: { question: "como cancelo uma limpeza?" } }

    assert_response :success
    assert_match(/no-store/, response.headers["Cache-Control"])
    assert_select "#assistant_answer .sabai-faq details[open] summary", text: "Posso cancelar uma limpeza?"
    assert_not_includes response.body, "Posso cancelar depois de aceitar?"

    sign_out @host
    sign_in @cleaner
    post assistant_path, params: { assistant: { question: "como cancelo uma limpeza?" } }
    assert_select "#assistant_answer .sabai-faq summary", text: "Posso cancelar depois de aceitar?"
    assert_select "#assistant_answer .sabai-faq summary", text: "Posso cancelar uma limpeza?", count: 0
  end

  test "a subject outside Sabai is declined in Portuguese without offering a ticket" do
    sign_in @host
    stub_router { [200, route_body("other", answer_status: "outside", sources: [])] }
    post assistant_path, params: { assistant: { question: "qual a capital da França?" } }

    assert_response :success
    assert_select "[role=status]", text: /Só posso ajudar com dúvidas/
    assert_select "#assistant_answer [data-assistant-outcome=outside]", count: 1
    assert_select ".sabai-faq", count: 0
    assert_select "form[action='#{support_tickets_path}']", count: 0
  end

  test "an undocumented integration gets localized help and a ticket even if the router says outside" do
    sign_in @host
    routes = stub_router { [200, route_body("other", answer_status: "outside", sources: [])] }
    writer = stub_chat { [200, selection_body] }

    { "O Sabai possui integração com Excel?" => [:en, :'pt-BR'],
      "Does Sabai integrate with Excel?" => [:'pt-BR', :en] }.each do |question, (interface_locale, reply_locale)|
      I18n.with_locale(interface_locale) do
        post assistant_path, params: { assistant: { question: question } }, as: :turbo_stream
      end

      assert_response :success
      assert_select "p[role=status]", text: I18n.t("sabai_chat.no_match", locale: reply_locale)
      assert_select "turbo-stream [data-assistant-outcome=no_match]", count: 1
      assert_select ".sabai-assistant-float__question strong", text: I18n.t("sabai_chat.you", locale: reply_locale)
      assert_select "summary", text: I18n.t("sabai_chat.support", locale: reply_locale)
      assert_select "select option[value=question]", text: I18n.t("sabai_chat.ticket_categories.question",
                                                                 locale: reply_locale)
      assert_select ".sabai-faq", count: 0
    end
    assert_equal 2, routes.size
    assert_empty writer
  end

  test "a question about a feature still offers support in its language when the provider fails" do
    sign_in @cleaner
    stub_router { [503, "{}"] }

    post assistant_path, params: { assistant: { question: "O Sabai possui integração com Excel?" } }

    assert_response :success
    assert_select "p[role=status]", text: I18n.t("sabai_chat.no_match", locale: :'pt-BR')
    assert_select "summary", text: I18n.t("sabai_chat.support", locale: :'pt-BR')
  end

  test "personal data in the question is blocked and not shown back" do
    sign_in @host
    post assistant_path, params: { assistant: { question: "qual o telefone do cleaner? o meu é 21 99999-8888" } }

    assert_response :success
    assert_select "[role=status]", text: /Não posso ajudar com dados pessoais/
    assert_not_includes response.body, "99999"
    assert_select "form[action='#{support_tickets_path}']", count: 0
  end

  test "nobody else's data ever appears in an answer" do
    other = create_user(:cleaner, "secret-cleaner@example.test", name: "Zuleica Secret")
    property = create_property(create_user(:host, "secret-host@example.test"), name: "Zebra House")

    sign_in @host
    ["Zuleica", "secret-cleaner", "Zebra House", "who is #{other.name}?", property.name].each do |query|
      post assistant_path, params: { assistant: { question: query } }
      assert_select ".sabai-faq", { count: 0 }, query
      assert_not_includes response.body, "secret-cleaner@example.test"
    end
  end

  test "the suggested ticket is opened by the person, as themselves" do
    sign_in @cleaner
    post assistant_path, params: { assistant: { question: "O Sabai oferece reembolso?" } }
    subject = css_select("input[name='support_ticket[subject]']").first["value"]

    assert_difference -> { SupportTicket.where(user: @cleaner).count }, 1 do
      post support_tickets_path,
           params: { support_ticket: { category: "question", subject: subject, body: "Please help" } }
    end
    assert_equal "Assistant: O Sabai oferece reembolso?", SupportTicket.last.subject
  end

  test "bad input is refused, the question is escaped and stays out of the logs" do
    sign_in @host
    [{ assistant: { question: "a" } }, { assistant: "text" }, { assistant: { question: ["x"] } }, {}].each do |params|
      post assistant_path, params: params
      assert_response :unprocessable_entity
      assert_select "[role=alert]", text: /Type at least 3 characters/
    end

    post assistant_path, params: { assistant: { question: "how do I cancel?" } }, as: :json
    assert_response :success
    assert_equal "text/html", response.media_type

    post assistant_path, params: { assistant: { question: "<script>alert(1)</script> weather" } }
    assert_not_includes response.body, "<script>alert(1)</script>"

    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    assert_equal "[FILTERED]", filter.filter(assistant: { question: "private" })[:assistant][:question]
  end
end
