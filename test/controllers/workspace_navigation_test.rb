require "test_helper"
require_relative "../support/booking_test_helpers"

class WorkspaceNavigationTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "workspace-host@example.test")
    @cleaner = create_user(:cleaner, "workspace-cleaner@example.test")
  end

  test "host cleaner and admin sidebars use the text-only Sabai wordmark" do
    accounts = [
      [@host, host_bookings_path],
      [@cleaner, cleaner_bookings_path],
      [create_user(:admin, "workspace-admin@example.test"), admin_root_path]
    ]

    accounts.each do |user, path|
      sign_in user
      get path

      assert_response :success
      assert_select ".sabai-sidebar > a.sabai-brand", text: "Sabai"
      assert_select ".sabai-sidebar .sabai-brand svg", count: 0
    end
  end

  test "a host without properties can open Find cleaners and add a property" do
    create_property(create_user(:host, "another-host@example.test"))
    sign_in @host

    get host_find_cleaners_path
    assert_response :success
    assert_select ".sabai-sidebar a[aria-current=page][href=?]", host_find_cleaners_path
    assert_select "main p", "Please add a property first."
    assert_select 'main nav[aria-label="Breadcrumb"]', count: 0
    assert_select "main a[href=?]", new_host_property_path, text: "Add property"
    assert_select "main form", count: 0
  end

  test "Find cleaners opens the host's first property by ID and supports changing it" do
    foreign = create_property(create_user(:host, "foreign-host@example.test"))
    first = create_property(@host, name: "Zulu")
    sign_in @host

    get host_find_cleaners_path
    assert_redirected_to new_host_property_booking_path(first)
    second = create_property(@host, name: "Alpha")

    get host_find_cleaners_path
    assert_redirected_to new_host_property_booking_path(first)
    follow_redirect!
    assert_select ".sabai-sidebar a[aria-current=page][href=?]", host_find_cleaners_path
    assert_select 'main nav[aria-label="Breadcrumb"]', count: 0
    assert_select "#search_property_id option[selected][value=?]", first.id.to_s
    assert_select "#search_property_id option[value=?]", foreign.id.to_s, count: 0

    get new_host_property_booking_path(first), params: { search_property_id: second.id }
    assert_redirected_to new_host_property_booking_path(second)
    follow_redirect!
    assert_select "#search_property_id option[selected][value=?]", second.id.to_s

    get host_properties_path
    assert_select "a[href=?]", new_host_property_booking_path(second), text: "Request cleaning"
    get new_host_property_booking_path(second)
    assert_select "#search_property_id option[selected][value=?]", second.id.to_s

    get new_host_property_booking_path(first), params: { search_property_id: foreign.id }
    assert_response :not_found
    get new_host_property_booking_path(foreign)
    assert_response :not_found
  end

  test "login and logout separate the menus and direct routes by role" do
    log_in(@host)
    assert_redirected_to host_bookings_path
    follow_redirect!
    assert_menu("host", @host, present_path: host_find_cleaners_path, absent_path: cleaner_jobs_path)
    assert_profile_dropdown(@host, edit_user_registration_path)

    get cleaner_bookings_path
    assert_redirected_to root_path

    submit_sidebar_logout(host_bookings_path)
    get host_find_cleaners_path
    assert_redirected_to new_user_session_path
    follow_redirect!
    assert_select ".sabai-sidebar", count: 0

    # Login after a protected visit can use a stored URL. Verify gates with the new session.
    log_in(@cleaner)
    get cleaner_bookings_path
    assert_menu("cleaner", @cleaner, present_path: cleaner_jobs_path, absent_path: host_find_cleaners_path)
    assert_profile_dropdown(@cleaner, edit_cleaner_profile_path)

    get host_find_cleaners_path
    assert_redirected_to root_path
    follow_redirect!
    assert_redirected_to cleaner_bookings_path

    submit_sidebar_logout(cleaner_bookings_path)
    get cleaner_bookings_path
    assert_redirected_to new_user_session_path
    follow_redirect!
    assert_select ".sabai-sidebar", count: 0
  end

  test "host indicators link to matching operational lists and keep properties in navigation" do
    property = create_property(@host)
    starts_at = 2.days.from_now.change(hour: 10)
    create_availability(@cleaner, starts_at.wday)
    pending = request_booking(host: @host, cleaner: @cleaner, property: property,
                              starts_at: starts_at, ends_at: starts_at + 1.hour)
    accepted = request_booking(host: @host, cleaner: @cleaner, property: property,
                               starts_at: starts_at + 2.hours, ends_at: starts_at + 3.hours)
    accepted.accept!
    declined = request_booking(host: @host, cleaner: @cleaner, property: property,
                               starts_at: starts_at + 4.hours, ends_at: starts_at + 5.hours)
    declined.decline!
    sign_in @host

    get host_bookings_path
    assert_select ".sabai-sidebar a[href=?]", host_properties_path
    assert_select ".sabai-metrics a[href=?]", host_bookings_path(filter: "today", anchor: "cleanings"),
                  text: "Today’s cleanings"
    assert_select ".sabai-metrics a[href=?]", host_bookings_path(filter: "upcoming", anchor: "cleanings"),
                  text: "Upcoming cleanings"
    assert_select ".sabai-metrics a[href=?]", host_bookings_path(filter: "pending", anchor: "cleanings"),
                  text: "Pending requests"
    assert_select ".sabai-metrics a[href=?]", host_bookings_path(filter: "attention", anchor: "cleanings"),
                  text: "Needs attention"

    get host_bookings_path(filter: "upcoming")
    assert_select "#cleanings h1", "Upcoming cleanings"
    assert_select "#cleanings a[href=?]", host_booking_path(accepted)
    assert_select "#cleanings a[href=?]", host_booking_path(declined), count: 0

    get host_bookings_path(filter: "pending")
    assert_select "#cleanings h1", "Pending requests"
    assert_select "#cleanings a[href=?]", host_booking_path(pending)
    assert_select "#cleanings a[href=?]", host_booking_path(accepted), count: 0
  end

  test "booking details highlight their section and link back to the matching list" do
    property = create_property(@host)
    starts_at = 2.days.from_now.change(hour: 10)
    create_availability(@cleaner, starts_at.wday)
    booking = request_booking(host: @host, cleaner: @cleaner, property: property,
                              starts_at: starts_at, ends_at: starts_at + 1.hour)

    sign_in @host
    get host_booking_path(booking)
    assert_select ".sabai-sidebar a[aria-current=page][href=?]", host_bookings_path(anchor: "cleanings")
    assert_select "main a[href=?]", host_bookings_path(anchor: "cleanings"), text: "Back to my cleanings"

    sign_in @cleaner
    get cleaner_booking_path(booking)
    assert_select ".sabai-sidebar a[aria-current=page][href=?]", cleaner_requests_path
    assert_select "main a[href=?]", cleaner_requests_path, text: "Back to requests"
    patch decline_cleaner_booking_path(booking)
    assert_response :see_other
    assert_redirected_to cleaner_requests_path
  end

  private

  def log_in(user)
    post user_session_path, params: { user: { email: user.email, password: "password" } }
  end

  def submit_sidebar_logout(dashboard_path)
    get dashboard_path
    assert_select ".sabai-menu-toggle[aria-controls=workspace-navigation]"
    assert_select "#workspace-navigation > nav + form[action=?][method=post]", destroy_user_session_path do |forms|
      assert_select "button.sabai-logout", text: "Log out"
      assert_select "input[name=_method][value=delete]"
      post forms.first["action"], params: { _method: forms.first.at_css("input[name=_method]")["value"] }
    end
    assert_redirected_to root_path
  end

  def assert_menu(role, user, present_path:, absent_path:)
    assert_select "aside#workspace-sidebar-#{role}-#{user.id}[data-turbo-permanent]"
    assert_select ".sabai-sidebar a[href=?]", present_path
    assert_select ".sabai-sidebar a[href=?]", absent_path, count: 0
    assert_select "meta[name=turbo-cache-control][content=no-cache]"
  end

  def assert_profile_dropdown(user, profile_path)
    assert_select ".sabai-profile button[data-bs-toggle=dropdown][aria-expanded=false]"
    assert_select ".sabai-profile .dropdown-header", user.name
    assert_select ".sabai-profile a[href=?]", profile_path, text: "My profile"
    assert_select ".sabai-profile form[action=?] input[name=_method][value=delete]", destroy_user_session_path
    assert_select ".sabai-sidebar a[href=?]", profile_path, count: 0
  end
end
