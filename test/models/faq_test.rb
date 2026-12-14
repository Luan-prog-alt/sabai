require "test_helper"

class FaqTest < ActiveSupport::TestCase
  test "hosts and cleaners each have at least ten questions of their own" do
    host = Faq.for(:host)
    cleaner = Faq.for("cleaner")

    assert_operator host.size, :>=, 10
    assert_operator cleaner.size, :>=, 10
    assert_not_equal host.map(&:question), cleaner.map(&:question)
  end

  test "every entry has a question and an answer, and no question repeats inside a profile" do
    Faq::ROLES.each do |role|
      entries = Faq.for(role)

      assert entries.all? { |entry| entry.question.present? && entry.answer.present? }, role
      assert_equal entries.size, entries.map(&:question).uniq.size, role
    end
  end

  test "the help text follows the rule it explains: no contact details" do
    Faq::ROLES.flat_map { |role| Faq.for(role) }.each do |entry|
      assert_nil ContactFilter::RULES.slice(:link, :handle, :phone).keys.find { |rule|
        ContactFilter::RULES[rule].match?("#{entry.question} #{entry.answer}")
      }, entry.question
    end
  end

  test "the other ways of asking are text without contact details, and are optional" do
    entries = Faq::ROLES.flat_map { |role| Faq.for(role) }

    assert(entries.all? { |entry| entry.also_asked.is_a?(Array) && entry.also_asked.all?(String) })
    assert_operator entries.count { |entry| entry.also_asked.any? }, :>=, 20
    entries.flat_map(&:also_asked).each { |asked| assert_nil AssistantGuard.reason_for(asked), asked }
  end

  test "other roles get nothing" do
    assert_empty Faq.for(:admin)
    assert_empty Faq.for(nil)
  end
end
