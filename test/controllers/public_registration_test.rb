require "test_helper"

class PublicRegistrationTest < ActionDispatch::IntegrationTest
  test "both registration links offer only the public account fields and preselect the requested role" do
    %w[host cleaner].each do |role|
      get new_user_registration_path(role: role)
      assert_response :success
      fields = css_select("form [name]").pluck(:name).select { |name| name.start_with?("user[") }
      assert_equal %w[user[email] user[name] user[password] user[password_confirmation] user[role]], fields.uniq.sort
      assert_equal %w[host cleaner], css_select("form input[type=radio]").pluck(:value)
      assert_equal [role], css_select("form input[type=radio][checked]").pluck(:value)
    end
  end

  test "a manual role choice survives a validation error and professional fields are ignored at sign up" do
    get new_user_registration_path(role: "host")
    attributes = { name: "New Cleaner", email: "signup@example.test", role: "cleaner",
                   password: "password", password_confirmation: "mismatch" }
    assert_no_difference("User.count") { post user_registration_path, params: { user: attributes } }
    assert_response :unprocessable_entity
    assert_equal ["cleaner"], css_select("form input[type=radio][checked]").pluck(:value)

    attributes.merge!(password_confirmation: "password", price_per_cleaning: 95, neighborhoods: "Centro", bio: "Bio")
    assert_difference("User.count") { post user_registration_path, params: { user: attributes } }
    assert_redirected_to cleaner_bookings_path
    cleaner = User.find_by!(email: attributes[:email])
    assert_predicate cleaner, :cleaner?
    assert_equal 0, cleaner.price_per_cleaning
    assert_nil cleaner.neighborhoods
    assert_nil cleaner.bio
  end
end
