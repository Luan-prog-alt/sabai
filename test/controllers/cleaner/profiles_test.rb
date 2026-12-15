require "test_helper"
require_relative "../../support/rating_test_helpers"

class CleanerProfilesTest < ActionDispatch::IntegrationTest
  include RatingTestHelpers

  test "shows only the cleaner's received reviews and keeps them visible after a failed save" do
    cleaner = create_rated_cleaner("Morgan", ratings: [5])
    review_a_cleaning(cleaner, 4).update!(comment: "The kitchen was spotless.")
    create_rated_cleaner("Riley", ratings: [1])

    sign_in cleaner
    get edit_cleaner_profile_path

    assert_response :success
    assert_select 'section[aria-labelledby="cleaner-reviews-heading"]' do
      assert_select "p", text: %r{4\.5 / 5\s+from 2 reviews}
      assert_equal ["4 / 5", "5 / 5"],
                   css_select('section[aria-labelledby="cleaner-reviews-heading"] li strong').map(&:text)
      assert_select "li p", text: "The kitchen was spotless."
    end

    patch cleaner_profile_path, params: { user: { price_per_cleaning: -1 } }

    assert_response :unprocessable_entity
    assert_select 'section[aria-labelledby="cleaner-reviews-heading"] li p', text: "The kitchen was spotless."
  end
end
