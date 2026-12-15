require "test_helper"

class AssistantPanelTest < ActiveSupport::TestCase
  test "hosts and cleaners get a closed panel with a uniquely named form field" do
    %i[host cleaner].each do |role|
      html = panel_for(User.new(role: role))

      assert_equal "false", html.at_css("button[aria-controls='workspace-assistant-panel']")["aria-expanded"]
      assert html.at_css("#workspace-assistant-panel[hidden][role='dialog']")
      assert_empty html.css(".sabai-assistant-float__suggestions")

      form = html.at_css("form[action='/assistant'][method='post'][data-turbo='true']")
      assert form
      assert_equal "true", form["data-turbo-stream"]
      panel_id = html.at_css(".sabai-assistant-float")["id"]
      assert_equal "#{panel_id}-composer", form.ancestors("turbo-frame").first["id"]
      assert_includes form["data-action"], "keydown->chat-composer#submitOnEnter"
      assert_includes html.at_css(".sabai-assistant-float")["data-action"], "assistant-panel:reset->chat-composer#reset"
      assert form.at_css("label[for='workspace_assistant_assistant_question']")
      assert form.at_css("button[type='submit'][aria-label='Send question'] i[aria-hidden='true']")
      assert form.at_css("details > summary > .sabai-assistant-chevron[aria-hidden='true']")
      question = form.at_css("textarea#workspace_assistant_assistant_question[name='assistant[question]']")
      assert question
      assert_equal "1", question["rows"]
      assert_equal "Ask Sabai a question…", question["placeholder"]
      assert_includes form.at_css("##{question['aria-describedby']}").text, "Your question is not saved."
    end
  end

  test "chat composer has all required targets and restores scroll after navigation" do
    %i[host cleaner].each do |role|
      html = panel_for(User.new(role: role))
      panel = html.at_css(".sabai-assistant-float")

      %w[field form history loading loadingText notice submit].each do |target|
        assert panel.at_css("[data-chat-composer-target~='#{target}']"),
               "Missing chat composer target: #{target} for #{role}"
      end

      assert_includes panel["data-action"],
                      "turbo:load@document->assistant-panel#scrollToBottom"
    end
  end

  test "visitors and admins have no panel" do
    assert_empty panel_for(nil).css("[data-controller~='assistant-panel']")
    assert_empty panel_for(User.new(role: :admin)).css("[data-controller~='assistant-panel']")
  end

  private

  def panel_for(user)
    html = ApplicationController.render(partial: "assistants/panel", locals: { user: user })
    Nokogiri::HTML.fragment(html)
  end
end
