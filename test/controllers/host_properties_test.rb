require "test_helper"
require_relative "../support/booking_test_helpers"

class HostPropertiesTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  KUULA_TOUR = "https://kuula.co/share/collection/abc12?fs=0&audio=0&thumbs=1"
  KUULA_PANORAMA = "https://kuula.co/share/hzjcg?logo=1&info=1&fs=0&vr=0&sd=1&autop=5&autopalt=1&audio=0&thumbs=1"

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

  test "multiple photos can be added on create and an empty update preserves them" do
    post host_properties_path, params: {
      property: { name: "Studio", address: "100 Main Street", neighborhood: "Downtown",
                  bedrooms: 1, bathrooms: 1, photo: [photo_upload, photo_upload] }
    }
    assert_redirected_to host_properties_path
    property = @host.properties.find_by!(name: "Studio")
    blob_ids = property.photo.blobs.ids
    assert_equal 2, blob_ids.size
    assert property.photo.blobs.all? { |blob| blob.service.exist?(blob.key) }

    patch host_property_path(property), params: { property: { name: "Renamed", photo: [] } }
    assert_redirected_to host_properties_path
    assert_equal blob_ids.sort, property.reload.photo.blobs.ids.sort
    get edit_host_property_path(property)
    assert_select "input[type=file][name='property[photo][]'][multiple]"
    assert_select "img[alt='Current property photo']", 2
    assert_select "form[data-turbo-confirm]", 2 do |forms|
      assert forms.all? { |form| form["data-turbo-confirm"] == "Remove this photo?" }
    end
  end

  test "host registration requires a photo but an old property can still be edited without one" do
    assert_no_difference "Property.count" do
      post host_properties_path, params: { property: {
        name: "No photo", address: "100 Main Street", neighborhood: "Downtown", bedrooms: 1, bathrooms: 1
      } }
      assert_response :unprocessable_entity
      assert_select "[role=alert] li", text: "Photo must include at least one photo"
    end

    patch host_property_path(@property), params: { property: { name: "Renamed legacy property" } }
    assert_redirected_to host_properties_path
    assert_equal "Renamed legacy property", @property.reload.name
    assert_not @property.photo.attached?
  end

  test "the last photo is protected until the host adds a replacement" do
    attach_photo(@property)
    original = @property.primary_photo
    @property.photo = []
    assert_not @property.save
    assert_equal original, @property.reload.primary_photo

    patch host_property_path(@property), params: { remove_photo_id: original.id }
    assert_response :unprocessable_entity
    assert_equal original, @property.reload.primary_photo

    patch host_property_path(@property), params: { property: { photo: [photo_upload] } }
    assert_redirected_to host_properties_path
    patch host_property_path(@property), params: { remove_photo_id: original.id }
    assert_redirected_to edit_host_property_path(@property)
    assert_equal 1, @property.reload.photo_attachments.count
    assert_not_equal original, @property.primary_photo
  end

  test "the host can create edit and clear a Kuula tour while preserving its query and photos" do
    post host_properties_path, params: { property: {
      name: "Tour property", address: "100 Main Street", neighborhood: "Downtown",
      bedrooms: 1, bathrooms: 1, virtual_tour_url: KUULA_TOUR, photo: [photo_upload]
    } }
    assert_redirected_to host_properties_path
    property = @host.properties.find_by!(name: "Tour property")
    assert_equal KUULA_TOUR, property.virtual_tour_url
    attachment = property.primary_photo

    assert_tour_displayed(property, KUULA_TOUR)

    patch host_property_path(property), params: { property: { virtual_tour_url: " #{KUULA_PANORAMA} " } }
    assert_redirected_to host_properties_path
    assert_equal KUULA_PANORAMA, property.reload.virtual_tour_url
    assert_tour_displayed(property, KUULA_PANORAMA)

    patch host_property_path(property), params: { property: { virtual_tour_url: "" } }
    assert_redirected_to host_properties_path
    assert_nil property.reload.virtual_tour_url
    assert_equal attachment, property.primary_photo
  end

  test "the overview renders the media variants in compact linked cards" do
    original_cache = Rails.cache
    @property.update!(virtual_tour_url: KUULA_TOUR)
    static_property = create_property(@host, name: "One photo")
    gallery_property = create_property(@host, name: "Two photos")
    photo_tour_property = create_property(@host, name: "One photo and tour", virtual_tour_url: KUULA_TOUR)
    gallery_tour_property = create_property(@host, name: "Two photos and tour", virtual_tour_url: KUULA_TOUR)
    empty_property = create_property(@host, name: "Property without a cover")
    attach_photo(static_property)
    attach_photo(photo_tour_property)
    2.times { attach_photo(gallery_property) }
    2.times { attach_photo(gallery_tour_property) }

    cover_url = "https://kuula.co/shareimg/example/cover.jpg"
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    Rails.cache.write(["kuula-cover", URI.parse(KUULA_TOUR).path], cover_url)
    get host_bookings_path

    assert_response :success
    assert_select ".host-overview-property" do |cards|
      cards_by_path = cards.index_by { |card| card.at_css("h3 a")["href"] }
      tour_only = cards_by_path.fetch(edit_host_property_path(@property))
      assert_select tour_only, "button img[src=?]", cover_url
      assert_select tour_only, "[data-controller='property-carousel']", count: 0

      static = cards_by_path.fetch(edit_host_property_path(static_property))
      assert_select static, "img[src^='/rails/active_storage/blobs/']", count: 1
      assert_select static, "[data-controller='property-carousel']", count: 0

      gallery = cards_by_path.fetch(edit_host_property_path(gallery_property))
      assert_select gallery, ".sabai-photo-carousel-slide", count: 2
      assert_select gallery, ".sabai-tour-trigger", count: 0

      [[photo_tour_property, 2], [gallery_tour_property, 3]].each do |property, slides|
        card = cards_by_path.fetch(edit_host_property_path(property))
        assert_select card, ".sabai-photo-carousel-slide", count: slides
        assert_select card, "img.is-current[src^='/rails/active_storage/blobs/']", count: 1
        assert_select card, ".sabai-photo-carousel-slide:nth-child(#{slides})[inert] button img[src=?]", cover_url
        assert_select card, ".sabai-photo-carousel-indicators button", count: slides
        assert_select card, "a button", count: 0
      end

      empty = cards_by_path.fetch(edit_host_property_path(empty_property))
      assert_select empty, ".host-overview-property-media .fa-house"
    end
  ensure
    Rails.cache = original_cache
  end

  test "a failed cover lookup keeps the tour available in Properties and Host Overview" do
    original_start = Net::HTTP.method(:start)
    @property.update!(virtual_tour_url: KUULA_TOUR)
    attach_photo(@property)
    Net::HTTP.define_singleton_method(:start) { |*| raise Zlib::DataError, "invalid gzip response" }

    [host_properties_path, host_bookings_path].each do |path|
      get path

      assert_response :success
      assert_select "button[aria-controls='property-tour-#{@property.id}'] .sabai-tour-cover-placeholder"
      assert_select "dialog#property-tour-#{@property.id} + template script[data-kuula=?]", KUULA_TOUR
    end
  ensure
    Net::HTTP.define_singleton_method(:start, original_start)
  end

  test "a stale schema cannot silently discard an edited Kuula tour" do
    original_ignored_columns = Property.ignored_columns
    Property.ignored_columns = original_ignored_columns + ["virtual_tour_url"]
    patch host_property_path(@property), params: { property: { virtual_tour_url: KUULA_PANORAMA } }
    assert_response :unprocessable_entity
    assert_select "[role=alert] li", text: /server schema is out of date/
  ensure
    Property.ignored_columns = original_ignored_columns
  end

  test "an invalid virtual tour cannot replace the stored Kuula link" do
    @property.update!(virtual_tour_url: KUULA_TOUR)
    invalid_urls = [
      "http://kuula.co/share/abc12", "https://kuula.co.example.test/share/abc12",
      "https://kuula.co@evil.example/share/abc12", "https://kuula.co/post/abc12",
      "https://kuula.co/share/abc12?html=%3Cscript%3E", "<script src='https://kuula.co/share/abc12'></script>"
    ]
    invalid_urls.each do |url|
      patch host_property_path(@property), params: { property: { virtual_tour_url: url } }
      assert_response :unprocessable_entity
      assert_equal KUULA_TOUR, @property.reload.virtual_tour_url
    end
  end

  test "another host cannot set a virtual tour on a property" do
    foreign = create_property(create_user(:host, "other-tour-owner@example.test"))
    patch host_property_path(foreign), params: { property: { virtual_tour_url: KUULA_TOUR } }
    assert_response :not_found
    assert_nil foreign.reload.virtual_tour_url
  end

  test "new uploads append to the existing photo association" do
    attach_photo(@property)
    original = @property.photo_attachments.first
    patch host_property_path(@property), params: { property: { photo: [photo_upload] } }
    assert_redirected_to host_properties_path
    assert_equal 2, @property.reload.photo_attachments.count
    assert_equal original, @property.primary_photo
  end

  test "an invalid file rejects the whole batch and leaves the existing photo visible" do
    attach_photo(@property)
    original_ids = @property.photo.blobs.ids
    invalid = Rack::Test::UploadedFile.new(
      StringIO.new("Plain text"), "image/png", original_filename: "not-an-image.png"
    )

    patch host_property_path(@property), params: { property: { photo: [photo_upload, invalid] } }
    assert_response :unprocessable_entity
    assert_select "[role=alert] li", text: "Photo must be a JPEG, PNG or WebP image"
    assert_select "img[alt='Current property photo']", 1
    assert_equal original_ids, @property.reload.photo.blobs.ids
  end

  test "a photo larger than five megabytes is rejected" do
    image = File.binread(Rails.root.join("app/assets/images/sabai-cleaning.webp"))
    upload = Rack::Test::UploadedFile.new(
      StringIO.new(image.ljust(5.megabytes + 1, "\0")), "image/webp", original_filename: "large.webp"
    )

    patch host_property_path(@property), params: { property: { photo: [upload] } }
    assert_response :unprocessable_entity
    assert_select "[role=alert] li", text: "Photo must be 5 MB or smaller"
    assert_empty @property.reload.photo.blobs.ids
  end

  test "the photo limit includes the existing collection" do
    attach_photo(@property)

    patch host_property_path(@property), params: { property: { photo: Array.new(10) { photo_upload } } }
    assert_response :unprocessable_entity
    assert_select "[role=alert] li", text: "Photo collection must contain at most 10 photos"
    assert_equal 1, @property.reload.photo_attachments.count

    patch host_property_path(@property), params: { property: { photo: Array.new(9) { photo_upload } } }
    assert_redirected_to host_properties_path
    assert_equal 10, @property.reload.photo_attachments.count
  end

  test "only the owner can remove a single attachment from its property" do
    2.times { attach_photo(@property) }
    first, second = @property.photo_attachments.order(:id)
    other = create_property(create_user(:host, "other-photo-owner@example.test"))
    attach_photo(other)
    foreign = other.photo_attachments.first

    patch host_property_path(other), params: { remove_photo_id: foreign.id }
    assert_response :not_found
    sign_in @host
    patch host_property_path(@property), params: { remove_photo_id: foreign.id }
    assert_response :not_found
    sign_in @host
    assert ActiveStorage::Attachment.exists?(foreign.id)

    patch host_property_path(@property), params: { remove_photo_id: first.id }
    assert_redirected_to edit_host_property_path(@property)
    assert_equal [second], @property.reload.photo_attachments.to_a
  end

  private

  def assert_tour_displayed(property, url)
    get edit_host_property_path(property)
    assert_response :success
    assert_select "input[name='property[virtual_tour_url]']" do |fields|
      assert_equal url, fields.first["value"]
    end

    get host_properties_path
    assert_response :success
    assert_select "button[aria-controls='property-tour-#{property.id}']", text: "Explore 360°"
    assert_select "dialog#property-tour-#{property.id} + template script[data-kuula]" do |scripts|
      assert_equal url, scripts.first["data-kuula"]
    end

    get host_bookings_path
    assert_response :success
    assert_select ".host-overview-property h3", text: property.name
    assert_select ".host-overview-property button[aria-controls='property-tour-#{property.id}']", text: "Explore 360°"
  end

  def photo_upload
    Rack::Test::UploadedFile.new(Rails.root.join("app/assets/images/sabai-cleaning.webp"), "image/webp")
  end

  def attach_photo(property)
    File.open(Rails.root.join("app/assets/images/sabai-cleaning.webp")) do |image|
      property.photo.attach(io: image, filename: "original.webp")
    end
  end
end
