require "test_helper"

class AdminMissingAreaTest < ActionDispatch::IntegrationTest
  test "an admin route whose controller does not exist yet answers not found" do
    get admin_hosts_path

    assert_response :not_found
  end
end
