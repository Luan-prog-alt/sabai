require "test_helper"
require_relative "../support/booking_test_helpers"

class WorkspaceNavigationTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "workspace-host@example.test")
    @cleaner = create_user(:cleaner, "workspace-cleaner@example.test")
  end

  test "a host without properties can open Find cleaners and add a property" do
    create_property(create_user(:host, "another-host@example.test"))
    sign_in @host

    get host_find_cleaners_path
    assert_response :success
    assert_select ".sabai-sidebar a[aria-current=page][href=?]", host_find_cleaners_path
    assert_select "main p", "Please add a property first."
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

    get cleaner_bookings_path
    assert_redirected_to root_path

    delete destroy_user_session_path
    get host_find_cleaners_path
    assert_redirected_to new_user_session_path
    follow_redirect!
    assert_select ".sabai-sidebar", count: 0

    # Login after a protected visit can use a stored URL. Verify gates with the new session.
    log_in(@cleaner)
    get cleaner_bookings_path
    assert_menu("cleaner", @cleaner, present_path: cleaner_jobs_path, absent_path: host_find_cleaners_path)

    get host_find_cleaners_path
    assert_redirected_to root_path
    follow_redirect!
    assert_redirected_to cleaner_bookings_path
  end

  test "booking details highlight their section and return to the dashboard anchor" do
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
    assert_select ".sabai-sidebar a[aria-current=page][href=?]", cleaner_bookings_path(anchor: "requests")
    assert_select "main a[href=?]", cleaner_bookings_path(anchor: "requests"), text: "Back to requests"
    patch decline_cleaner_booking_path(booking)
    assert_response :see_other
    assert_redirected_to cleaner_bookings_path(anchor: "requests")
  end

  private

  def log_in(user)
    post user_session_path, params: { user: { email: user.email, password: "password" } }
  end

  def assert_menu(role, user, present_path:, absent_path:)
    assert_select "aside#workspace-sidebar-#{role}-#{user.id}[data-turbo-permanent]"
    assert_select ".sabai-sidebar a[href=?]", present_path
    assert_select ".sabai-sidebar a[href=?]", absent_path, count: 0
    assert_select "meta[name=turbo-cache-control][content=no-cache]"
  end
end
