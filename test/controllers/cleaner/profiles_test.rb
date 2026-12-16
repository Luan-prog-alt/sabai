require "test_helper"
require_relative "../../support/rating_test_helpers"

class CleanerProfilesTest < ActionDispatch::IntegrationTest
  include RatingTestHelpers

  test "shows separate forms for the cleaner's profile and weekly availability" do
    cleaner = create_user(:cleaner, "profile@example.test")
    create_availability(cleaner, 1)
    sign_in cleaner

    get edit_cleaner_profile_path

    assert_response :success
    assert_select ".sabai-overview-return a[href=?]", cleaner_bookings_path, text: /Back to Overview/
    assert_select ".sabai-sidebar a[href=?]", edit_cleaner_availability_path, count: 0
    assert_select "section[aria-labelledby=cleaner-profile-heading] form[action=?]", cleaner_profile_path do
      assert_select "input[name='user[name]']", count: 1
      assert_select "input[type=time]", count: 0
    end
    assert_select "section#availability details.cleaner-availability-disclosure:not([open])"
    assert_select "section#availability form[action=?]", cleaner_availability_path do
      assert_select "fieldset", count: 7
      assert_select "input[name='availabilities[1][enabled]'][checked]"
      assert_select "input[name='availabilities[1][starts_at]'][value='08:00']"
      assert_select "input[name='user[name]']", count: 0
    end
  end

  test "saving availability leaves the profile intact and shows invalid hours alongside it" do
    cleaner = create_user(:cleaner, "availability@example.test")
    sign_in cleaner

    patch cleaner_availability_path, params: {
      availabilities: { "1" => { enabled: "1", starts_at: "09:00", ends_at: "17:00" } },
      user: { name: "Other name" }
    }
    assert_redirected_to edit_cleaner_profile_path
    assert_equal "availability", cleaner.reload.name

    patch cleaner_availability_path, params: {
      availabilities: { "1" => { enabled: "1", starts_at: "18:00", ends_at: "10:00" } }
    }

    assert_response :unprocessable_entity
    assert_select "section#availability details.cleaner-availability-disclosure[open]"
    assert_select "section#availability [role=alert]", text: /must be after the start time/
    assert_select "section#availability input[name='availabilities[1][starts_at]'][value='18:00']"
    assert_select "form[action=?] input[name='user[name]'][value='availability']", cleaner_profile_path
    assert_equal "09:00", cleaner.availabilities.find_by!(wday: 1).starts_at.strftime("%H:%M")
  end

  test "saving profile leaves availability intact and shows it after a validation error" do
    cleaner = create_user(:cleaner, "weekly@example.test")
    availability = create_availability(cleaner, 1)
    sign_in cleaner

    patch cleaner_profile_path, params: { user: { name: "Updated profile" }, availabilities: {} }
    assert_redirected_to edit_cleaner_profile_path
    assert_equal "Updated profile", cleaner.reload.name

    patch cleaner_profile_path, params: { user: { price_per_cleaning: -1 } }

    assert_response :unprocessable_entity
    assert_select "section[aria-labelledby=cleaner-profile-heading] [role=alert]"
    assert_select "section#availability input[name='availabilities[1][starts_at]'][value='08:00']"
    assert_equal "08:00", availability.reload.starts_at.strftime("%H:%M")
  end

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
