require "test_helper"

class AdminAuthenticationTest < ActionDispatch::IntegrationTest
  test "unauthenticated visitors cannot access admin areas" do
    [admin_hosts_path, admin_properties_path, admin_cleaners_path].each do |path|
      get path
      assert_redirected_to new_user_session_path
    end
  end
end
