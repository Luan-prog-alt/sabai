require "test_helper"
require_relative "../support/rating_test_helpers"

class AdminCleanersTest < ActionDispatch::IntegrationTest
  include RatingTestHelpers

  setup do
    @admin = create_user(:admin, "admin@example.test")
    @rated = create_rated_cleaner("Rita", ratings: [5, 4])
    @new_cleaner = create_user(:cleaner, "nina@example.test", name: "Nina", price_per_cleaning: 90)
  end

  test "the admin sees every cleaner with rating, price and completed cleanings" do
    sign_in @admin
    get admin_cleaners_path

    assert_response :success
    assert_select "#cleaners-count", text: "2 cleaners"
    assert_select "##{dom_id(@rated)}", text: /Rita.*4\.5.*2 reviews.*\$100\.00\s*2\s*Active/m
    assert_select "##{dom_id(@new_cleaner)}", text: /Nina.*No reviews.*\$90\.00\s*0\s*Active/m
    assert_select "nav a[href=?]", admin_cleaners_path
  end

  test "the admin deactivates and reactivates a cleaner" do
    sign_in @admin

    patch admin_cleaner_path(@rated), params: { user: { active: false } }
    assert_redirected_to admin_cleaners_path
    assert_not @rated.reload.active?
    follow_redirect!
    assert_select "##{dom_id(@rated)}", text: /Inactive.*Activate/m

    patch admin_cleaner_path(@rated), params: { user: { active: true } }
    assert @rated.reload.active?
  end

  test "only the active flag changes" do
    sign_in @admin

    patch admin_cleaner_path(@rated), params: { user: { active: false, role: "admin", price_per_cleaning: 1 } }

    @rated.reload
    assert_equal ["cleaner", 100, false], [@rated.role, @rated.price_per_cleaning, @rated.active?]
  end

  test "a host account cannot be changed from the cleaners panel" do
    sign_in @admin

    patch admin_cleaner_path(@rating_host), params: { user: { active: false } }

    assert_response :not_found
    assert @rating_host.reload.active?
  end

  test "hosts and cleaners cannot open or use the panel" do
    [@rating_host, @new_cleaner].each do |user|
      sign_in user
      get admin_cleaners_path
      assert_redirected_to root_path
      patch admin_cleaner_path(@rated), params: { user: { active: false } }
      assert @rated.reload.active?
      sign_out user
    end
  end
end
