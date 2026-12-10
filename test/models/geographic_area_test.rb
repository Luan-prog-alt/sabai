require "test_helper"
require_relative "../support/booking_test_helpers"

class GeographicAreaTest < ActiveSupport::TestCase
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "geographic-host@example.test")
    @cleaner = create_user(:cleaner, "geographic-cleaner@example.test", neighborhoods: "Centro, Itaúna")
    @area = create_area
  end

  test "identity normalizes spelling while keeping homonyms in different cities separate" do
    duplicate = GeographicArea.new(country_code: " br ", state: "rj", city: " SAQUAREMA ", neighborhood: "CENTRÔ")
    assert_not duplicate.valid?
    assert duplicate.errors.added?(:normalized_neighborhood, :taken, value: "centro")

    other = create_area(city: "Rio de Janeiro")
    assert_not_equal @area.id, other.id
    assert_equal "Centro", @area.neighborhood
    assert_not @area.update(city: "Maricá")
    assert @area.reload.update(neighborhood: "CENTRO")
  end

  test "normalization preserves distinct names written in non Latin scripts" do
    assert_not_equal GeographicArea.normalize_component("渋谷"), GeographicArea.normalize_component("新宿")
  end

  test "database enforces identity even when model validations are bypassed" do
    duplicate = @area.dup

    assert_raises(ActiveRecord::RecordNotUnique) do
      GeographicArea.transaction(requires_new: true) { duplicate.save!(validate: false) }
    end
  end

  test "a cleaner serves multiple areas but only has one primary area" do
    other = create_area(city: "Rio de Janeiro")
    primary = @cleaner.cleaner_service_areas.create!(geographic_area: @area, primary: true)
    secondary = @cleaner.cleaner_service_areas.create!(geographic_area: other)

    assert_equal [@area.id, other.id].sort, @cleaner.service_areas.ids.sort
    assert_equal "Centro, Itaúna", @cleaner.reload.neighborhoods
    assert_not secondary.update(primary: true)
    assert_not @cleaner.cleaner_service_areas.build(geographic_area: @area).valid?
    assert_not @host.cleaner_service_areas.build(geographic_area: other).valid?

    assert_raises(ActiveRecord::RecordNotUnique) do
      CleanerServiceArea.transaction(requires_new: true) { secondary.update_column(:primary, true) }
    end

    primary.update!(primary: false)
    assert secondary.update(primary: true)
  end

  test "legacy property and cleaner remain usable without structured areas" do
    property = create_property(@host, neighborhood: "Centro")
    assert property.update(notes: "Use the side gate")
    assert_equal "100 Main Street", property.reload.address
    assert_nil property.geographic_area_id

    assert @cleaner.update(bio: "Professional cleaner")
    assert_empty @cleaner.service_areas
  end

  test "structured address normalizes a Brazilian CEP and keeps number and legacy text as strings" do
    property = create_property(@host, **structured_address, geographic_area: @area)
    assert_equal ["BR", "01234000", "RJ", "Saquarema", "12A"],
                 property.reload.values_at(:country_code, :postal_code, :state, :city, :street_number)
    assert_equal "100 Main Street", property.address
    assert_equal @area, property.geographic_area

    assert_not property.update(postal_code: "01234-00X")
    assert_not property.update(state: "XX")
  end

  test "changing city detaches a stale area and a new mismatched association is invalid" do
    property = create_property(@host, **structured_address, geographic_area: @area)
    property.update!(city: "Maricá")
    assert_nil property.reload.geographic_area_id

    assert_not property.update(geographic_area: @area)
    assert_includes property.errors[:geographic_area], "must match the property's location"
  end

  test "partial addresses are rejected and non Brazilian postal codes remain editable" do
    property = create_property(@host)
    assert_not property.update(city: "Saquarema")
    assert property.errors[:country_code].present?

    assert property.update(country_code: "CA", postal_code: "A1A 1A1", state: "NL",
                           city: "St. John's", street: "Water Street", street_number: "004")
    assert_equal "A1A 1A1", property.reload.postal_code
  end

  private

  def create_area(city: "Saquarema")
    GeographicArea.create!(country_code: "BR", state: "RJ", city: city, neighborhood: "Centro")
  end

  def structured_address
    { country_code: " br ", postal_code: "01234-000", state: "rj", city: " Saquarema ",
      neighborhood: "Centro", street: "Rua de Teste", street_number: "12A" }
  end
end
