require "test_helper"

class RoleRedirectTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  test "each role lands on its own area after login" do
    {
      host: host_bookings_path,
      cleaner: cleaner_bookings_path,
      admin: admin_bookings_path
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
end
