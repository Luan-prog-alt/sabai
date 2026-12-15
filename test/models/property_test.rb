require "test_helper"
require_relative "../support/booking_test_helpers"

class PropertyTest < ActiveSupport::TestCase
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "property-host@example.test")
  end

  test "short_street_address returns street and number for structured addresses without complement" do
    property = Property.new(
      user: @host,
      name: "Flat 1",
      use_structured_address: true,
      country_code: "BR",
      postal_code: "22410002",
      state: "RJ",
      city: "Rio de Janeiro",
      neighborhood: "Ipanema",
      street: "Rua Visconde de Pirajá",
      street_number: "450",
      address_complement: "Apto 802",
      bedrooms: 2,
      bathrooms: 1
    )

    assert_equal "Rua Visconde de Pirajá, 450", property.short_street_address
  end

  test "short_street_address strips complements from legacy comma-separated addresses" do
    brazilian_legacy = Property.new(
      user: @host,
      name: "Copacabana Studio",
      address: "Rua Exemplo, 100, ap 301",
      neighborhood: "Copacabana"
    )
    no_number_legacy = Property.new(
      user: @host,
      name: "Gavea House",
      address: "Estrada da Gávea, s/n, casa 2",
      neighborhood: "Gávea"
    )
    english_legacy = Property.new(
      user: @host,
      name: "Sunset Loft",
      address: "100 Main Street, Apt 4B",
      neighborhood: "Downtown"
    )
    simple_legacy = Property.new(
      user: @host,
      name: "Simple Flat",
      address: "100 Main Street",
      neighborhood: "Downtown"
    )

    assert_equal "Rua Exemplo, 100", brazilian_legacy.short_street_address
    assert_equal "Estrada da Gávea, s/n", no_number_legacy.short_street_address
    assert_equal "100 Main Street", english_legacy.short_street_address
    assert_equal "100 Main Street", simple_legacy.short_street_address
  end

  test "short_street_address returns nil as a safe fallback for comma-less complements and ambiguous legacy formats" do
    [
      "Rua das Flores 120 apto 301",
      "100 Main Street Apt 4B",
      "100 Main Street #4B",
      "Av. Atlântica 1500 - Apto 901",
      "Rua das Flores 120 301",
      "100 Main Street 4B",
      "Edifício Central 501",
      "Condomínio Solar Bloco 2",
      "Apto 301, 100"
    ].each do |ambiguous_address|
      property = Property.new(user: @host, name: "Legacy Flat", address: ambiguous_address, neighborhood: "Copacabana")
      assert_nil property.short_street_address, "expected safe fallback for #{ambiguous_address.inspect}"
    end

    clean_no_comma = Property.new(user: @host, name: "Clean Flat", address: "Rua das Flores 120", neighborhood: "Lapa")
    assert_equal "Rua das Flores 120", clean_no_comma.short_street_address
  end
end
