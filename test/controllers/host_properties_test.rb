require "test_helper"
require_relative "../support/booking_test_helpers"

class HostPropertiesTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "property-host@example.test")
    @property = create_property(@host)
    sign_in @host
  end

  test "host can open the edit form and only list or manage their own properties" do
    other_host = create_user(:host, "other-property-host@example.test")
    other_property = create_property(other_host, name: "Another host's studio")

    get host_properties_path
    assert_response :success
    assert_select "h2", @property.name
    assert_select "h2", { text: other_property.name, count: 0 }

    get edit_host_property_path(@property)
    assert_response :success

    get edit_host_property_path(other_property)
    assert_response :not_found
    patch host_property_path(other_property), params: { property: { name: "Changed" } }
    assert_response :not_found
    delete host_property_path(other_property)
    assert_response :not_found
    assert_equal "Another host's studio", other_property.reload.name
  end

  test "invalid details are shown and a property without bookings can be removed" do
    patch host_property_path(@property), params: { property: { name: "", bathrooms: -1 } }
    assert_response :unprocessable_entity
    assert_select "[role=alert] li", text: "Name can't be blank"
    assert_select "[role=alert] li", text: "Bathrooms must be greater than or equal to 0"
    assert_equal "Apartment", @property.reload.name

    assert_difference("Property.count", -1) { delete host_property_path(@property) }
    assert_redirected_to host_properties_path
  end

  test "host can upload a photo and edit details without replacing it" do
    image = Rails.root.join("app/assets/images/sabai-cleaning.webp")
    photo = Rack::Test::UploadedFile.new(image, "image/webp")
    post host_properties_path, params: {
      property: { name: "Studio", address: "100 Main Street", neighborhood: "Downtown",
                  bedrooms: 1, bathrooms: 1, photo: photo }
    }
    assert_redirected_to host_properties_path
    property = @host.properties.find_by!(name: "Studio")
    blob = property.photo.blob
    assert blob.service.exist?(blob.key)

    patch host_property_path(property), params: { property: { name: "Renamed" } }
    assert_redirected_to host_properties_path
    assert_equal blob, property.reload.photo.blob

    get host_properties_path
    assert_select "article img", 1
  end

  test "host can replace an existing photo" do
    initial_image = Rails.root.join("app/assets/images/sabai-cleaning.webp")
    File.open(initial_image, "rb") do |image|
      @property.photo.attach(io: image, filename: "original.webp")
    end
    original_blob = @property.photo.blob

    replacement_image = Rails.root.join("app/assets/images/sabai-linens.webp")
    replacement = Rack::Test::UploadedFile.new(replacement_image, "image/webp")
    patch host_property_path(@property), params: { property: { photo: replacement } }
    assert_redirected_to host_properties_path

    blob = @property.reload.photo.blob
    assert_not_equal original_blob.id, blob.id
    assert_equal "sabai-linens.webp", blob.filename.to_s
    assert blob.service.exist?(blob.key)
  end

  test "a non-image upload produces a validation error" do
    upload = Rack::Test::UploadedFile.new(
      StringIO.new("Plain text"), "image/png", original_filename: "not-an-image.png"
    )
    patch host_property_path(@property), params: { property: { photo: upload } }
    assert_response :unprocessable_entity
    assert_select "[role=alert] li", text: "Photo must be a JPEG, PNG or WebP image"
    assert_not @property.reload.photo.attached?
  end
end
