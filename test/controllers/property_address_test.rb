require "test_helper"
require_relative "../support/booking_test_helpers"
require_relative "../support/area_test_helpers"

class PropertyAddressTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers
  include AreaTestHelpers

  setup do
    @host = create_user(:host, "address-host@example.test")
    sign_in @host
  end

  test "host can save a manually entered structured address and reuse an area without geocoding" do
    get new_host_property_path
    assert_response :success
    assert_select "h2", text: "Property address"
    assert_select "select[name='property[country_code]'] option[value=BR][selected]", text: "Brazil"
    assert_select "button[type=button][aria-label='Search postal code'][title='Search postal code']" do
      assert_select ".fa-magnifying-glass"
    end
    assert_select "input[name='property[postal_code]'][type=text][inputmode=numeric][maxlength=9]"
    assert_select "input[name='property[street_number]'][required]"

    with_map_lookup(->(*) { flunk "saving must not call Mapbox" }) do
      assert_difference "GeographicArea.count", 1 do
        post host_properties_path, params: { property: address_params.merge(name: "Beach House", photo: [photo_upload]) }
        assert_redirected_to host_properties_path
      end
      assert_no_difference "GeographicArea.count" do
        post host_properties_path, params: { property: address_params.merge(name: "Studio", neighborhood: "centrô", photo: [photo_upload]) }
        assert_redirected_to host_properties_path
      end
    end

    property = @host.properties.find_by!(name: "Beach House")
    assert_equal "Rua de Teste, 12A, Unit 3, Centro, Saquarema - RJ, 28990000, BR", property.address
    assert_equal property.geographic_area_id, @host.properties.find_by!(name: "Studio").geographic_area_id
    assert_nil property.area_point
  end

  test "editing a structured address associates the new geographic area" do
    post host_properties_path, params: { property: address_params.merge(name: "Beach House", photo: [photo_upload]) }
    property = @host.properties.find_by!(name: "Beach House")
    get edit_host_property_path(property)
    assert_select "input[name='property[street_number]'][value='12A']"

    patch host_property_path(property), params: { property: { city: "Maricá", street: "Rua Nova" } }
    assert_redirected_to host_properties_path
    assert_equal "Maricá", property.reload.geographic_area.city
    assert_match(/Rua Nova/, property.address)
  end

  test "legacy edit keeps the original address and photo unless conversion is selected and valid" do
    property = create_property(@host)
    original_blob = attach_photo(property)

    get edit_host_property_path(property)
    assert_select "p", text: /100 Main Street/
    assert_select "img[alt='Current property photo']"

    edit_without_conversion = address_params.merge(use_structured_address: "0", bedrooms: 4)
    patch host_property_path(property), params: { property: edit_without_conversion }
    assert_redirected_to host_properties_path
    assert_equal "100 Main Street", property.reload.address
    assert_nil property.country_code
    assert_equal 4, property.bedrooms
    assert_equal original_blob, property.photo.blobs.first

    assert_no_difference "GeographicArea.count" do
      patch host_property_path(property), params: { property: address_params.merge(city: "") }
      assert_response :unprocessable_entity
      assert_select "p", text: /100 Main Street/
      assert_select "img[alt='Current property photo']"
    end
    assert_equal "100 Main Street", property.reload.address
    assert_equal original_blob, property.photo.blobs.first
  end

  test "explicit conversion keeps the photo and discards coordinates for the old location" do
    property = place(create_property(@host), LEBLON)
    original_blob = attach_photo(property)

    with_map_lookup(->(*) { flunk "conversion must not call Mapbox" }) do
      patch host_property_path(property), params: { property: address_params }
      assert_redirected_to host_properties_path
    end
    assert_equal "Saquarema", property.reload.geographic_area.city
    assert_nil property.area_point
    assert_equal original_blob, property.photo.blobs.first
  end

  test "structured updates cannot change another host's property" do
    other = create_property(create_user(:host, "other-address-host@example.test"))
    assert_no_difference "GeographicArea.count" do
      patch host_property_path(other), params: { property: address_params }
      assert_response :not_found
    end
    assert_nil other.reload.country_code
  end

  private

  def photo_upload
    Rack::Test::UploadedFile.new(Rails.root.join("app/assets/images/sabai-cleaning.webp"), "image/webp")
  end

  def attach_photo(property)
    photo = Rails.root.join("app/assets/images/sabai-cleaning.webp")
    File.open(photo) { |image| property.photo.attach(io: image, filename: "current.webp", content_type: "image/webp") }
    property.photo.blobs.first
  end

  def address_params
    { use_structured_address: "1", country_code: "BR", postal_code: "28990-000", state: "rj",
      city: "Saquarema", neighborhood: "Centro", street: "Rua de Teste", street_number: "12A",
      address_complement: "Unit 3" }
  end
end
