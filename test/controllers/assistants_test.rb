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
    get faq_path
    assert_select "a[href='#{assistant_path}']", text: "Ask the assistant"

    get assistant_path
    assert_response :success
    assert_select "form[action='#{assistant_path}'][method=post] textarea[name='assistant[question]'][maxlength='500']"
    assert_select "#assistant_answer", count: 0
  end

  test "a written answer is shown escaped, marked as AI and followed by the entries it used" do
    sign_in @host
    stub_chat { [200, chat_body("Yes, <b>up to 4 hours</b> before the start.")] }

    post assistant_path, params: { assistant: { question: "can I cancel a cleaning?" } }

    assert_response :success
    assert_select "#assistant_answer p[role=status]", text: "Yes, <b>up to 4 hours</b> before the start."
    assert_select "#assistant_answer b", count: 0
    assert_select "#assistant_answer p", text: /Written by AI/
    assert_select "#assistant_answer details summary", text: "Can I cancel a cleaning?"
  end

  test "the form says the question goes to the AI provider only when that is true" do
    sign_in @host
    get assistant_path
    assert_select "form p", text: /not saved/
    assert_select "form p", text: /AI provider/, count: 0

    stub_embeddings { [500, "{}"] }
    get assistant_path
    assert_select "form p", text: /sent to our AI provider/
  end

  test "each profile is answered from its own help page" do
    sign_in @host
    post assistant_path, params: { assistant: { question: "como cancelo uma limpeza?" } }

    assert_response :success
    assert_match(/no-store/, response.headers["Cache-Control"])
    assert_select "#assistant_answer .sabai-faq details[open] summary", text: "Can I cancel a cleaning?"
    assert_not_includes response.body, "Can I cancel after accepting?"

    sign_out @host
    sign_in @cleaner
    post assistant_path, params: { assistant: { question: "como cancelo uma limpeza?" } }
    assert_select "#assistant_answer .sabai-faq summary", text: "Can I cancel after accepting?"
    assert_select "#assistant_answer .sabai-faq summary", text: "Can I cancel a cleaning?", count: 0
  end

  test "a subject outside Sabai is declined and offers a ticket filled with the question" do
    sign_in @host
    post assistant_path, params: { assistant: { question: "qual a capital da França?" } }

    assert_response :success
    assert_select "[role=status]", text: /I can only help with how Sabai works/
    assert_select ".sabai-faq", count: 0
    assert_select "form[action='#{support_tickets_path}']" do
      assert_select "input[name='support_ticket[subject]'][value='Assistant: qual a capital da França?']"
      assert_select "textarea[name='support_ticket[body]']", text: /capital da França/
    end
  end

  test "personal data in the question is blocked and not shown back" do
    sign_in @host
    post assistant_path, params: { assistant: { question: "qual o telefone do cleaner? o meu é 21 99999-8888" } }

    assert_response :success
    assert_select "[role=status]", text: /I cannot help with phone numbers/
    assert_not_includes response.body, "99999"
    assert_equal "", css_select("input[name='support_ticket[subject]']").first["value"].to_s
    assert_equal "", css_select("textarea[name='support_ticket[body]']").first.text.strip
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
    post assistant_path, params: { assistant: { question: "qual a capital da França?" } }
    subject = css_select("input[name='support_ticket[subject]']").first["value"]

    assert_difference -> { SupportTicket.where(user: @cleaner).count }, 1 do
      post support_tickets_path,
           params: { support_ticket: { category: "question", subject: subject, body: "Please help" } }
    end
    assert_equal "Assistant: qual a capital da França?", SupportTicket.last.subject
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
