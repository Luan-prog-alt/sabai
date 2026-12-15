require "test_helper"
require_relative "../support/booking_test_helpers"

# Ticket e ajuda: cada pessoa só enxerga o que é seu, e o admin responde pela fila dele.
class SupportTicketsTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  SECRET = "My keypad stopped working".freeze

  setup do
    @host = create_user(:host, "help-host@example.test", name: "Helena Host")
    @other_host = create_user(:host, "help-other-host@example.test", name: "Nora Host")
    @cleaner = create_user(:cleaner, "help-cleaner@example.test", name: "Caio Cleaner", price_per_cleaning: 100)
    @admin = create_user(:admin, "help-admin@example.test", name: "Ada Admin")
    (0..6).each { |wday| create_availability(@cleaner, wday) }
    @starts_at = 3.days.from_now.change(hour: 10, min: 0)
    @booking = request_booking(host: @host, cleaner: @cleaner, property: create_property(@host, name: "Help Loft"),
                               starts_at: @starts_at, ends_at: @starts_at + 2.hours)
    @ticket = SupportTicket.open_for(@host, category: "failure", subject: "Keypad problem", body: SECRET)
  end

  test "a host opens a ticket about one of their cleanings and sees it in their list" do
    sign_in @host
    get new_support_ticket_path(booking_id: @booking.id)
    assert_select "select[name='support_ticket[booking_id]'] option[selected][value='#{@booking.id}']"

    assert_difference -> { @host.support_tickets.count }, 1 do
      post support_tickets_path, params: { support_ticket: {
        category: "question", subject: "Late checkout", body: "Can I move the cleaning?", booking_id: @booking.id
      } }
    end
    ticket = @host.support_tickets.order(:id).last
    assert_redirected_to support_ticket_path(ticket)
    assert_equal @booking, ticket.booking

    get support_tickets_path
    assert_select ".sabai-booking-row", text: /Late checkout/
    assert_select ".sabai-booking-row", text: /Keypad problem/
  end

  test "an invalid ticket shows the form again and saves nothing" do
    sign_in @cleaner

    assert_no_difference -> { SupportTicket.count } do
      post support_tickets_path, params: { support_ticket: { category: "question", subject: "", body: "" } }
    end
    assert_response :unprocessable_entity
    assert_select "[role=alert]", text: /Subject can't be blank/
  end

  test "another person gets not found on every page and action of a ticket" do
    [@other_host, @cleaner].each do |outsider|
      [[:get, support_ticket_path(@ticket), {}],
       [:post, reply_support_ticket_path(@ticket), { support_ticket_message: { body: "Me too" } }],
       [:patch, close_support_ticket_path(@ticket), {}]].each do |verb, path, params|
        sign_in outsider
        public_send(verb, path, params: params)

        assert_response :not_found, "#{outsider.email} #{verb} #{path}"
        assert_not_includes response.body, SECRET
      end

      sign_in outsider
      get support_tickets_path
      assert_response :success
      assert_not_includes response.body, "Keypad problem"
      sign_out outsider
    end

    assert @ticket.reload.open?
    assert_equal 1, @ticket.messages.count
  end

  test "a ticket cannot cite somebody else's cleaning" do
    sign_in @other_host
    get new_support_ticket_path(booking_id: @booking.id)
    assert_not_includes response.body, "Help Loft"

    post support_tickets_path, params: { support_ticket: {
      category: "complaint", subject: "About a neighbour", body: "Tell me about it", booking_id: @booking.id
    } }
    assert_nil @other_host.support_tickets.order(:id).last.booking
  end

  test "owner fields come from the session, never from the form" do
    sign_in @cleaner
    post support_tickets_path, params: { support_ticket: {
      category: "question", subject: "Forged", body: "Who am I?", user_id: @host.id, status: "closed"
    } }

    ticket = SupportTicket.order(:id).last
    assert_equal [@cleaner.id, "open"], [ticket.user_id, ticket.status]
  end

  test "the admin answers from the queue and the owner sees the answer" do
    sign_in @admin
    get admin_support_tickets_path
    assert_select "td", text: "Keypad problem"

    get admin_support_ticket_path(@ticket)
    assert_select ".sabai-message", text: /Helena Host \(host\).*#{SECRET}/m

    post reply_admin_support_ticket_path(@ticket), params: { support_ticket_message: { body: "Try the spare key." } }
    assert_redirected_to admin_support_ticket_path(@ticket)
    assert @ticket.reload.answered?

    sign_out @admin
    sign_in @host
    get support_ticket_path(@ticket)
    assert_select ".sabai-message", text: /Sabai team.*Try the spare key\./m
    assert_not_includes response.body, @admin.email
    assert_not_includes response.body, "Ada Admin"

    post reply_support_ticket_path(@ticket), params: { support_ticket_message: { body: "It worked, thanks." } }
    assert @ticket.reload.open?
    patch close_support_ticket_path(@ticket)
    assert @ticket.reload.closed?

    post reply_support_ticket_path(@ticket), params: { support_ticket_message: { body: "One more" } }
    assert_equal "This ticket is closed.", flash[:alert]
    assert_equal 3, @ticket.messages.count
  end

  test "the admin queue filters by status and ignores an unknown one" do
    SupportTicket.open_for(@cleaner, category: "suggestion", subject: "Dark mode", body: "Please").close!
    sign_in @admin

    get admin_support_tickets_path(status: "closed")
    assert_select "td", text: "Dark mode"
    assert_select "td", text: "Keypad problem", count: 0

    get admin_support_tickets_path(status: "nonsense")
    assert_select "td", text: "Keypad problem"
  end

  test "hosts and cleaners are kept out of the admin queue, and admins use only the queue" do
    [@host, @cleaner].each do |user|
      sign_in user
      get admin_support_ticket_path(@ticket)
      assert_redirected_to root_path
      post reply_admin_support_ticket_path(@ticket), params: { support_ticket_message: { body: "As admin" } }
      assert_redirected_to root_path
      sign_out user
    end

    sign_in @admin
    get support_tickets_path
    assert_redirected_to root_path
    get faq_path
    assert_redirected_to root_path
    assert_equal 1, @ticket.messages.count
  end

  test "visitors are sent to sign in" do
    [support_tickets_path, support_ticket_path(@ticket), new_support_ticket_path, faq_path,
     admin_support_tickets_path].each do |path|
      get path
      assert_redirected_to new_user_session_path, path
    end
  end

  test "both help URLs show the profile FAQ and the signed-in user's ticket history" do
    cleaner_ticket = SupportTicket.open_for(@cleaner, category: "question", subject: "Schedule question",
                                                      body: "Can I change my schedule?")
    profiles = {
      @host => [host_bookings_path, "How do I request a cleaning?", @ticket, cleaner_ticket],
      @cleaner => [cleaner_bookings_path, "How do I receive cleaning requests?", cleaner_ticket, @ticket]
    }
    profiles.each do |user, (overview, question, ticket, other_ticket)|
      sign_in user
      [support_tickets_path, faq_path].each do |path|
        get path
        assert_response :success
        assert_select "h1", text: "Help & Support"
        assert_select ".sabai-overview-return a[href='#{overview}']", text: /Back to Overview/
        assert_select "nav a[aria-current=page][href='#{support_tickets_path}']", text: "Help & Support", count: 1
        assert_select "nav a[href='#{faq_path}']", count: 0
        assert_select "main a[href='#{assistant_path}']", text: "Ask the assistant"
        assert_select "main a[href='#{new_support_ticket_path}']", text: "New ticket"
        assert_select "#frequently-asked-questions details.sabai-faq-entry", minimum: 10
        assert_select "#frequently-asked-questions summary", text: question
        assert_select "#frequently-asked-questions summary", text: profiles.fetch(other_ticket.user)[1], count: 0
        assert_select "#support-history a[href='#{support_ticket_path(ticket)}'] .sabai-booking-status", text: "Open"
        assert_select "#support-history a[href='#{support_ticket_path(other_ticket)}']", count: 0
      end
      sign_out user
    end
  end

  test "the cleaning conversation still links to a new ticket" do
    sign_in @host
    get host_booking_path(@booking)

    assert_select "#messages a[href='#{new_support_ticket_path(booking_id: @booking.id)}']"
  end

  test "the other party of a cited cleaning never sees the ticket" do
    about = SupportTicket.open_for(@host, category: "complaint", subject: "About the cleaner", body: "Arrived late")
    about.update!(booking: @booking)
    sign_in @cleaner

    get support_ticket_path(about)
    assert_response :not_found
    sign_in @cleaner
    get support_tickets_path
    assert_not_includes response.body, "About the cleaner"
  end

  test "a ticket about a cleaning never shows the address or the access instructions" do
    @booking.property.update!(access_instructions: "Gate code 9911")
    about = SupportTicket.open_for(@cleaner, category: "question", subject: "Where to park", body: "Is there a spot?",
                                             booking: @booking)
    pages = { @cleaner => [new_support_ticket_path(booking_id: @booking.id), support_ticket_path(about)],
              @admin => [admin_support_ticket_path(about)] }

    pages.each do |user, paths|
      sign_in user
      paths.each do |path|
        get path
        assert_response :success, path
        assert_includes response.body, "Help Loft", path
        assert_not_includes response.body, "100 Main Street", path
        assert_not_includes response.body, "Gate code 9911", path
      end
      sign_out user
    end
  end

  test "an admin cannot use the pages of the person who opened the ticket" do
    [[:get, support_ticket_path(@ticket), {}],
     [:post, reply_support_ticket_path(@ticket), { support_ticket_message: { body: "As the user" } }],
     [:patch, close_support_ticket_path(@ticket), {}]].each do |verb, path, params|
      sign_in @admin
      public_send(verb, path, params: params)
      assert_redirected_to root_path, "#{verb} #{path}"
    end

    assert @ticket.reload.open?
    assert_equal 1, @ticket.messages.count
  end

  test "the admin closes a ticket, and a closed ticket refuses a late answer" do
    [@host, @cleaner].each do |user|
      sign_in user
      patch close_admin_support_ticket_path(@ticket)
      assert_redirected_to root_path
      sign_out user
    end
    assert @ticket.reload.open?

    sign_in @admin
    patch close_admin_support_ticket_path(@ticket)
    assert_redirected_to admin_support_ticket_path(@ticket)
    assert @ticket.reload.closed?

    post reply_admin_support_ticket_path(@ticket), params: { support_ticket_message: { body: "Late answer" } }
    assert_redirected_to admin_support_ticket_path(@ticket)
    assert_equal "This ticket is closed.", flash[:alert]
    assert_equal 1, @ticket.messages.count
  end

  test "visitors cannot write either" do
    assert_no_difference [-> { SupportTicket.count }, -> { SupportTicketMessage.count }] do
      post support_tickets_path, params: { support_ticket: { category: "question", subject: "Hi", body: "Hi" } }
      assert_redirected_to new_user_session_path
      post reply_support_ticket_path(@ticket), params: { support_ticket_message: { body: "Hi" } }
      assert_redirected_to new_user_session_path
      patch close_support_ticket_path(@ticket)
      assert_redirected_to new_user_session_path
    end
    assert @ticket.reload.open?
  end

  test "ticket pages are never stored by the browser, and staff and user messages look different" do
    @ticket.reply!(author: @admin, body: "Answer from the team")
    sign_in @host
    get support_ticket_path(@ticket)
    assert_match(/no-store/, response.headers["Cache-Control"])

    sign_out @host
    sign_in @admin
    get admin_support_ticket_path(@ticket)
    assert_match(/no-store/, response.headers["Cache-Control"])
    assert_select ".sabai-message:not(.sabai-message-support)", text: /Helena Host \(host\)/
    assert_select ".sabai-message-support", count: 1
  end

  test "ticket text is rendered as text and filtered from the logs" do
    @ticket.reply!(author: @host, body: "<script>alert(1)</script>")
    sign_in @host
    get support_ticket_path(@ticket)
    assert_not_includes response.body, "<script>alert(1)</script>"

    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    assert_equal "[FILTERED]", filter.filter(support_ticket: { body: SECRET })[:support_ticket][:body]
    assert_equal "[FILTERED]", filter.filter(support_ticket: { subject: SECRET })[:support_ticket][:subject]
    assert_not_includes @ticket.inspect, "Keypad problem"
    assert_equal "[FILTERED]", filter.filter(support_ticket_message: { body: SECRET })[:support_ticket_message][:body]
  end
end
