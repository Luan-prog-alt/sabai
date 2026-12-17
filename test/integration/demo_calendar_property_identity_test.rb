require "test_helper"
require_relative "../support/booking_test_helpers"

class DemoCalendarPropertyIdentityTest < ActiveSupport::TestCase
  include BookingTestHelpers

  setup do
    @ana = create_user(:host, "ana.host@sabai.test")
    @bruno = create_user(:host, "bruno.host@sabai.test")
    fabio = create_user(:cleaner, "fabio.cleaner@sabai.test", neighborhoods: "Centro, Lapa")
    @properties = DemoCalendarDataset::Properties.new(@ana, fabio)
    @studio = create_property(@ana, name: "Copacabana Studio", address: "Rua Exemplo, 100, ap 301",
                                    neighborhood: "Copacabana")
    create_property(@ana, name: "Ipanema Two Bedroom", address: "Rua Modelo, 250, ap 502", neighborhood: "Ipanema")
  end

  test "reuses Ana's original Copacabana Studio" do
    assert_equal @studio, @properties.call.fetch(:studio)
  end

  test "reuses Ana's verified structured Copacabana Studio without changing its attributes" do
    @studio.update!(**structured_address)

    assert_no_changes -> { @studio.reload.attributes } do
      property = @properties.call.fetch(:studio)
      assert_equal @studio, property
      refute property.changed?
    end
  end

  test "rejects an unexpected Copacabana address even if another host owns a verified match" do
    @studio.update!(**structured_address, street_number: "1703")
    create_property(@bruno, name: @studio.name, **structured_address)

    error = assert_raises(DemoCalendarDataset::Conflict) { @properties.call }
    assert_includes error.message, "Missing Ana's verified property Copacabana Studio"
  end

  test "rejects ambiguous Copacabana matches when Ana owns both verified variants" do
    create_property(@ana, name: @studio.name, **structured_address)

    error = assert_raises(DemoCalendarDataset::Conflict) { @properties.call }
    assert_includes error.message, "Multiple properties match Copacabana Studio"
  end

  private

  def structured_address
    { use_structured_address: true, country_code: "BR", state: "RJ", city: "Rio de Janeiro",
      neighborhood: "Copacabana", street: "Avenida Atlântica", street_number: "1702", postal_code: "22021001" }
  end
end
