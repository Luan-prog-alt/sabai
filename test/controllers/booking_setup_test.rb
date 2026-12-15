require "test_helper"
require_relative "../support/booking_test_helpers"

class BookingSetupTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "host@example.test")
    @cleaner = create_user(:cleaner, "cleaner@example.test")
  end

  test "host can create and edit only their own properties" do
    sign_in @host
    get new_host_property_path
    assert_response :success

    post host_properties_path, params: {
      property: {
        name: "City Apartment",
        address: "50 Oak Street",
        neighborhood: "Central",
        bedrooms: 2,
        bathrooms: 1,
        photo: [Rack::Test::UploadedFile.new(Rails.root.join("app/assets/images/sabai-cleaning.webp"), "image/webp")]
      }
    }
    property = Property.find_by!(name: "City Apartment")
    assert_redirected_to host_properties_path

    patch host_property_path(property), params: { property: { name: "Renamed Apartment" } }
    assert_redirected_to host_properties_path
    assert_equal "Renamed Apartment", property.reload.name
  end

  test "cleaner can set weekly availability and incomplete ranges are rejected" do
    sign_in @cleaner
    get edit_cleaner_availability_path
    assert_redirected_to edit_cleaner_profile_path(anchor: "availability")
    follow_redirect!
    assert_response :success

    patch cleaner_availability_path, params: {
      availabilities: {
        "1" => { enabled: "1", starts_at: "08:00", ends_at: "16:00" }
      }
    }
    assert_redirected_to edit_cleaner_profile_path
    availability = @cleaner.availabilities.find_by!(wday: 1)
    assert_equal "08:00", availability.starts_at.strftime("%H:%M")
    assert_equal "16:00", availability.ends_at.strftime("%H:%M")

    patch cleaner_availability_path, params: {
      availabilities: {
        "1" => { enabled: "1", starts_at: "18:00", ends_at: "09:00" }
      }
    }
    assert_response :unprocessable_entity
    assert_equal "08:00", availability.reload.starts_at.strftime("%H:%M")
  end
end
