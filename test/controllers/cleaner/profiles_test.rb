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
    assert_select ".sabai-overview-return a[href=?]", cleaner_profile_path, text: /Back to profile/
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

    get edit_cleaner_availability_path
    assert_redirected_to edit_cleaner_profile_path(anchor: "availability")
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

    get cleaner_profile_path
    assert_select "section#availability dd", text: /9:00 AM.*5:00 PM/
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

  test "shows only the cleaner's received reviews on the read-only profile" do
    cleaner = create_rated_cleaner("Morgan", ratings: [5])
    review = review_a_cleaning(cleaner, 4)
    review.update!(comment: "The kitchen was spotless.")
    create_rated_cleaner("Riley", ratings: [1])

    sign_in cleaner
    get cleaner_profile_path

    assert_response :success
    assert_select 'section[aria-labelledby="cleaner-reviews-heading"]' do
      assert_select "p", text: %r{4\.5 / 5\s+from 2 reviews}
      assert_equal ["4 / 5", "5 / 5"],
                   css_select('section[aria-labelledby="cleaner-reviews-heading"] li strong').map(&:text)
      assert_select "li p", text: "The kitchen was spotless."
      assert_select "form", count: 0
    end

    patch cleaner_profile_path, params: { user: { reviews_attributes: { "0" => { id: review.id, rating: 1 } } } }

    assert_redirected_to edit_cleaner_profile_path
    assert_equal 4, review.reload.rating
    follow_redirect!
    assert_select "#cleaner-reviews-heading", count: 0
  end

  test "adds a profile photo inside the existing profile form and preserves professional data" do
    cleaner = create_rated_cleaner("Morgan", ratings: [5])
    cleaner.update!(name: "Morgan Silva", bio: "Vacation rentals", neighborhoods: "Ipanema")
    area = GeographicArea.resolve!(country_code: "BR", state: "RJ", city: "Rio de Janeiro", neighborhood: "Ipanema")
    cleaner.service_areas << area
    sign_in cleaner

    get edit_cleaner_profile_path
    assert_select ".sabai-profile-toggle span", text: "MS"
    assert_select "form[action=?][enctype='multipart/form-data']", cleaner_profile_path do
      assert_select "input[name='user[profile_photo_upload]']"
    end
    assert_select "form[action=?] input[name='user[profile_photo_upload]']", cleaner_availability_path, count: 0

    patch cleaner_profile_path, params: { user: { profile_photo_upload: png_upload } }
    assert_redirected_to edit_cleaner_profile_path
    assert cleaner.reload.profile_photo.attached?
    assert_predicate cleaner, :cleaner_profile_complete?
    assert_equal [area.id], cleaner.service_area_ids
    assert_equal "Vacation rentals", cleaner.bio
    assert_equal "Ipanema", cleaner.neighborhoods
    assert_equal 100, cleaner.price_per_cleaning
    follow_redirect!
    assert_select ".sabai-profile-toggle img"
    assert_select "#availability input[name='availabilities[1][enabled]'][checked]"

    get cleaner_profile_path
    assert_select "main header .sabai-avatar img"
    assert_select "section[aria-labelledby=cleaner-reviews-heading] li strong", text: "5 / 5"

    patch cleaner_profile_path, params: { user: { remove_profile_photo: "1" } }
    assert_redirected_to edit_cleaner_profile_path
    assert_not cleaner.reload.profile_photo.attached?

    get cleaner_profile_path
    assert_select "main header .sabai-avatar span", text: "MS"
  end

  test "rejects an oversized profile image with Brazilian Portuguese feedback" do
    cleaner = create_user(:cleaner, "oversized@example.test")
    sign_in cleaner
    patch locale_path, params: { locale: "pt-BR", return_to: edit_cleaner_profile_path }

    Tempfile.create(%w[large .png]) do |file|
      file.binmode
      file.write(File.binread(Rails.root.join("public/icon-32.png")))
      file.truncate(User::PROFILE_PHOTO_MAX_SIZE + 1)
      patch cleaner_profile_path, params: { user: { profile_photo_upload: Rack::Test::UploadedFile.new(file.path, "image/png") } }
    end

    assert_response :unprocessable_entity
    assert_select "[role=alert] li", text: "Foto de perfil deve ter até 5 MB"
    assert_select "label[for=user_profile_photo_upload]", text: "Foto de perfil"
    assert_not cleaner.reload.profile_photo.attached?
  end

  test "profile photo writes require the matching role and ignore a submitted account id" do
    cleaner = create_user(:cleaner, "owner@example.test")
    other = create_user(:cleaner, "other-cleaner@example.test")

    patch cleaner_profile_path, params: { user: { profile_photo_upload: png_upload } }
    assert_redirected_to new_user_session_path

    sign_in create_user(:host, "other-host@example.test")
    patch cleaner_profile_path, params: { user: { profile_photo_upload: png_upload } }
    assert_redirected_to root_path
    assert_not cleaner.reload.profile_photo.attached?

    sign_in cleaner
    patch host_profile_path, params: { user: { profile_photo_upload: png_upload } }
    assert_redirected_to root_path

    patch cleaner_profile_path, params: { user: { id: other.id, profile_photo_upload: png_upload } }
    assert_redirected_to edit_cleaner_profile_path
    assert cleaner.reload.profile_photo.attached?
    assert_not other.reload.profile_photo.attached?
  end

  test "the workspace links to the signed-in cleaner's professional profile" do
    cleaner = create_user(
      :cleaner, "private@example.test", name: "Casey Silva", bio: "Vacation rentals", neighborhoods: "Centro"
    )
    other = create_user(:cleaner, "other@example.test", name: "Other Cleaner")
    area = GeographicArea.resolve!(country_code: "BR", state: "RJ", city: "Rio de Janeiro", neighborhood: "Ipanema")
    cleaner.service_areas << area
    sign_in cleaner

    get cleaner_bookings_path
    assert_select ".sabai-profile-menu a[href=?]", cleaner_profile_path, text: "My profile"

    get cleaner_profile_path, params: { id: other.id }
    assert_response :success
    assert_select "main h1", text: "Casey Silva"
    assert_select "main header a[href=?]", edit_cleaner_profile_path, text: "Edit profile"
    assert_select "main dd p", text: "Vacation rentals"
    assert_select "main dd", text: "$100.00"
    assert_select "main dd", text: "Centro"
    assert_select "main dd li", text: "Ipanema, Rio de Janeiro, RJ"
    assert_select "main form", count: 0
    assert_not_includes response.body, cleaner.email
  end

  test "the read-only profile requires a signed-in cleaner" do
    get cleaner_profile_path
    assert_redirected_to new_user_session_path

    %i[host admin].each do |role|
      sign_in create_user(role, "#{role}-profile-reader@example.test")
      get cleaner_profile_path
      assert_redirected_to root_path
    end
  end

  private

  def png_upload
    Rack::Test::UploadedFile.new(Rails.root.join("public/icon-32.png"), "image/png")
  end
end
