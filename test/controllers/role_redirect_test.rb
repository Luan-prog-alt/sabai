require "test_helper"
require_relative "../support/booking_test_helpers"

class RoleRedirectTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  test "each role lands on its own area after login" do
    {
      host: host_bookings_path,
      cleaner: cleaner_bookings_path,
      admin: admin_root_path
    }.each do |role, path|
      user = create_user(role, "#{role}@example.test")

      post user_session_path, params: { user: { email: user.email, password: "password" } }
      assert_redirected_to path

      delete destroy_user_session_path
    end
  end

  test "a new account lands on its own area after sign up" do
    post user_registration_path, params: {
      user: {
        email: "new-cleaner@example.test",
        password: "password",
        password_confirmation: "password",
        name: "New Cleaner",
        role: "cleaner"
      }
    }

    assert_redirected_to cleaner_bookings_path
  end

  test "home sends signed-in users to their area and stays public for visitors" do
    get root_path
    assert_response :success

    sign_in create_user(:host, "host@example.test")
    get root_path
    assert_redirected_to host_bookings_path
  end

  test "a blocked user ends on their own area and still sees the alert" do
    sign_in create_user(:host, "host@example.test")

    get admin_bookings_path
    assert_redirected_to root_path
    follow_redirect!
    assert_redirected_to host_bookings_path
    follow_redirect!
    assert_response :success
    assert_select ".alert", text: /not authorized/
  end

  test "host and cleaner are blocked from the admin area" do
    { host: host_bookings_path, cleaner: cleaner_bookings_path }.each do |role, home|
      sign_in create_user(role, "#{role}@example.test")

      [admin_root_path, admin_bookings_path].each do |path|
        get path
        assert_redirected_to root_path
      end

      follow_redirect!
      assert_redirected_to home
      sign_out :user
    end
  end

  test "an admin opens the admin overview" do
    sign_in create_user(:admin, "admin@example.test")

    get admin_root_path
    assert_response :success
    assert_select "h1", text: "Admin overview"
  end

  test "the admin menu links only to areas that already exist" do
    sign_in create_user(:admin, "admin@example.test")
    get admin_root_path

    assert_select ".sabai-sidebar a[href=?]", admin_root_path
    assert_select ".sabai-sidebar a[href=?]", admin_bookings_path
    assert_select ".sabai-sidebar a[href=?]", admin_hosts_path
    assert_select ".sabai-sidebar a[href=?]", admin_properties_path
    assert_select ".sabai-sidebar a[href=?]", admin_cleaners_path
  end
end
