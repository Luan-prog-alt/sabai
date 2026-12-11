require "test_helper"
require_relative "../support/job_board_test_helpers"

# Busca do topo: cada pessoa só acha o que é dela, e o que a tela esconde não vira resultado.
class SearchesTest < ActionDispatch::IntegrationTest
  include JobBoardTestHelpers

  setup do
    setup_job_board
    @other_host = create_user(:host, "other-host@example.test", name: "Nora Host")
    @other_property = create_property(@other_host, name: "Zebra House", neighborhood: "Harbor")
    @booking = book(@host, @cleaner, @property)
    @other_booking = book(@other_host, @rival, @other_property)
    @booking.messages.create!(sender: @host, body: "Please bring the blue vacuum")
    @other_booking.messages.create!(sender: @other_host, body: "Please bring the blue ladder")
    SupportTicket.open_for(@host, category: "question", subject: "Blue invoice", body: "Where is it?")
    SupportTicket.open_for(@other_host, category: "question", subject: "Blue towels", body: "Missing")
    SupportTicket.open_for(@rival, category: "failure", subject: "Login", body: "My blue screen is stuck")
  end

  test "the search box sits beside the avatar for hosts and cleaners, not for admins" do
    [@host, @cleaner].each do |user|
      sign_in user
      get support_tickets_path
      assert_select ".sabai-profile form[role=search][action='#{search_path}'][method=get] input[type=search][name=q]"
      sign_out user
    end

    sign_in create_user(:admin, "search-admin@example.test")
    get admin_root_path
    assert_select "form[role=search]", count: 0
    get search_path(q: "blue")
    assert_redirected_to root_path
  end

  test "a host finds their own messages, tickets, cleanings and properties, and nothing from another host" do
    sign_in @host
    get search_path(q: "BLUE")

    assert_response :success
    assert_match(/no-store/, response.headers["Cache-Control"])
    assert_select "#search-messages + ul a[href='#{host_booking_path(@booking)}#messages']", text: /blue vacuum/
    assert_select "#search-tickets + ul a", text: /Blue invoice/
    assert_not_includes response.body, "blue ladder"
    assert_not_includes response.body, "Blue towels"
    assert_not_includes response.body, "blue screen"

    get search_path(q: "sunset")
    assert_select "#search-properties + ul a[href='#{edit_host_property_path(@property)}']", text: /Sunset Loft/
    assert_select "#search-cleanings + ul a[href='#{host_booking_path(@booking)}']",
                  text: /Sunset Loft.*#{Regexp.escape(I18n.l(@booking.starts_at, format: :short))}/m

    get search_path(q: "zebra")
    assert_select "[role=status]", text: /Nothing found/
    assert_not_includes response.body, "Zebra House"
    get search_path(q: "harbor")
    assert_select ".sabai-search-group", count: 0
  end

  test "a ticket is also found by the text of its messages, only by its owner" do
    sign_in @rival
    get search_path(q: "blue screen")
    assert_select "#search-tickets + ul a", text: /Login/

    sign_out @rival
    sign_in @cleaner
    get search_path(q: "blue screen")
    assert_select ".sabai-search-group", count: 0
  end

  test "a cleaner finds their cleanings and messages, never those of another cleaner" do
    sign_in @cleaner
    get search_path(q: "sunset")
    assert_select "#search-cleanings + ul a[href='#{cleaner_booking_path(@booking)}']", text: /Sunset Loft.*Downtown/m
    assert_select "#search-properties", count: 0

    get search_path(q: "blue")
    assert_select "#search-messages + ul a[href='#{cleaner_booking_path(@booking)}#messages']", text: /blue vacuum/
    assert_not_includes response.body, "blue ladder"

    get search_path(q: "zebra")
    assert_select ".sabai-search-group", count: 0
  end

  test "the address and the access instructions are never searched nor shown" do
    @booking.accept!
    [@host, @cleaner].each do |user|
      sign_in user
      ["Main Street", "100 Main", "Keypad", "1234"].each do |private_text|
        get search_path(q: private_text)
        assert_select ".sabai-search-group", { count: 0 }, "#{user.email} #{private_text}"
      end
      get search_path(q: "sunset")
      assert_not_includes response.body, "100 Main Street"
      assert_not_includes response.body, "Keypad code"
      sign_out user
    end
  end

  test "a host finds a cleaning by the cleaner's name, a cleaner does not search hosts by name" do
    sign_in @host
    get search_path(q: "caio")
    assert_select "#search-cleanings + ul a[href='#{host_booking_path(@booking)}']"
    get search_path(q: "rita")
    assert_select ".sabai-search-group", count: 0

    sign_out @host
    sign_in @cleaner
    get search_path(q: "helena")
    assert_select ".sabai-search-group", count: 0
    get search_path(q: "cleaner@example")
    assert_select ".sabai-search-group", count: 0
  end

  test "a cleaner finds only the jobs they applied to, by neighborhood and never by property name" do
    flat = create_property(@host, name: "Marigold Flat", neighborhood: "Riverside")
    job = create_job_post(property: flat, starts_at: @starts_at + 1.day, ends_at: @starts_at + 1.day + 2.hours,
                          note: "Bring gloves")
    create_availability(@cleaner, (@starts_at + 1.day).wday)
    apply_to(job, @cleaner, 90)

    sign_in @cleaner
    get search_path(q: "riverside")
    assert_select "#search-jobs + ul a[href='#{cleaner_job_path(job)}']", text: /2 bedrooms in Riverside/
    assert_not_includes response.body, "Marigold"
    get search_path(q: "gloves")
    assert_select "#search-jobs + ul a", count: 1
    get search_path(q: "marigold")
    assert_select ".sabai-search-group", count: 0

    sign_out @cleaner
    sign_in @rival
    %w[riverside gloves].each do |query|
      get search_path(q: query)
      assert_select ".sabai-search-group", { count: 0 }, query
    end

    sign_out @rival
    sign_in @host
    get search_path(q: "marigold")
    assert_select "#search-jobs + ul a[href='#{host_job_post_path(job)}']", text: /Marigold Flat/
  end

  test "each profile searches its own help page" do
    sign_in @host
    get search_path(q: "request a cleaning")
    assert_select "#search-faq + .sabai-faq summary", text: "How do I request a cleaning?"
    get search_path(q: "receive cleaning requests")
    assert_select "#search-faq", count: 0

    sign_out @host
    sign_in @cleaner
    get search_path(q: "receive cleaning requests")
    assert_select "#search-faq + .sabai-faq summary", text: "How do I receive cleaning requests?"
  end

  test "wildcards are plain text, short queries ask for more, and the query is escaped" do
    sign_in @host
    ["%%", "__", "%a%_"].each do |query|
      get search_path(q: query)
      assert_select ".sabai-search-group", { count: 0 }, query
    end

    ["", " ", "a"].each do |query|
      get search_path(q: query)
      assert_select "[role=status]", text: /Type at least 2 characters/
    end
    get search_path
    assert_response :success
    [{ nested: "blue" }, ["blue"]].each do |not_text|
      get search_path(q: not_text)
      assert_select "[role=status]", text: /Type at least 2 characters/
      assert_select "#workspace-search[value]", count: 0
      assert_not_includes response.body, "nested"
    end
    get search_path(q: "bl\u0000ue")
    assert_response :success
    assert_select "#search-messages + ul a", text: /blue vacuum/

    get search_path(q: "<script>alert(1)</script>")
    assert_not_includes response.body, "<script>alert(1)</script>"
    get search_path(q: "blue" * 100)
    assert_select "input[name=q][maxlength='#{Search::MAX_LENGTH}']"
    assert_response :success
  end

  test "visitors are sent to sign in, and the query stays out of the logs" do
    get search_path(q: "blue")
    assert_redirected_to new_user_session_path

    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    assert_equal "[FILTERED]", filter.filter(q: "blue vacuum")[:q]
    assert_equal "Late", filter.filter(question: "Late")[:question]
    assert_no_match(/blue/, filter.filter("q[nested]" => "blue").to_s)
  end

  private

  def book(host, cleaner, property)
    request_booking(host: host, cleaner: cleaner, property: property,
                    starts_at: @starts_at, ends_at: @starts_at + 2.hours)
  end
end
