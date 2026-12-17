class DemoCalendarDataset
  class Properties
    ANNEX_NAME = "Estúdio do Arco".freeze
    POINTS = {
      "Centro" => [-22.906, -43.177], "Lapa" => [-22.914, -43.184], "Glória" => [-22.921, -43.177],
      "Copacabana" => [-22.972, -43.185], "Ipanema" => [-22.984, -43.203], "Leblon" => [-22.984, -43.223],
      "Botafogo" => [-22.951, -43.184], "Flamengo" => [-22.934, -43.174], "Barra da Tijuca" => [-23.001, -43.366]
    }.freeze

    def initialize(host, cleaner)
      @host = host
      @service_areas = cleaner.service_areas.to_a
      @neighborhoods = cleaner.neighborhoods.to_s.split(",").map { |name| GeographicArea.normalize_component(name) }
    end

    def serves?(property)
      covers?(property.slice(*Property::GEOGRAPHIC_FIELDS).symbolize_keys)
    end

    def call
      primary, nearby, outside = scenario_areas
      structured_studio = {
        address: "Avenida Atlântica, 1702, Copacabana, Rio de Janeiro - RJ, 22021001, BR",
        street: "Avenida Atlântica", street_number: "1702", **location("Copacabana"), postal_code: "22021001"
      }
      studio = original_property!("Copacabana Studio", "Rua Exemplo, 100, ap 301",
                                  structured_address: structured_studio)
      apartment = original_property!("Ipanema Two Bedroom", "Rua Modelo, 250, ap 502")
      live = fixture_property(@host, "Janela do Porto", primary, 11)
      annex = fixture_property(@host, ANNEX_NAME, nearby, 11)
      extra_names = @host.properties.where.not(id: [studio, apartment, live, annex].filter_map(&:id))
                         .order(:name).pluck(:name)
      puts "Preserve Ana's unrelated properties: #{extra_names.join(', ')}" if extra_names.any?

      bruno = User.host.find_by(email: "bruno.host@sabai.test")
      raise Conflict, "Missing verified host bruno.host@sabai.test." unless bruno

      morning = partner_property(1, bruno, "Refúgio da Praça", primary)
      afternoon = partner_property(2, bruno, "Flat da Travessa", nearby)
      { studio: studio, apartment: apartment, live: live, annex: annex, morning: morning, afternoon: afternoon,
        busy: fixture_property(bruno, "Loft do Mercado", nearby, 11),
        outside: fixture_property(bruno, "Flat da Restinga", outside, 11) }
    end

    private

    def original_property!(name, address, structured_address: nil)
      named = @host.properties.where(name: name)
      matches = named.where(address: address)
      matches = matches.or(named.where(structured_address)) if structured_address
      properties = matches.limit(2).to_a
      raise Conflict, "Multiple properties match #{name} for #{@host.email}." if properties.many?

      properties.first || raise(Conflict, "Missing Ana's verified property #{name}.")
    end

    def scenario_areas
      served, outside = POINTS.keys.partition { |area| covers?(location(area)) }
      primary = served.first
      unless primary && outside.any?
        raise Conflict,
              "Fabio needs a supported Rio service area and one outside-area comparison."
      end

      nearby = served.drop(1).find { |area| Area.distance_km(POINTS.fetch(area), POINTS.fetch(primary)) <= 3 }
      [primary, nearby || primary, outside.last]
    end

    def location(neighborhood)
      { country_code: "BR", state: "RJ", city: "Rio de Janeiro", neighborhood: neighborhood }
    end

    def covers?(location)
      if @service_areas.any?
        @service_areas.any? { |area| area.matches_location?(**location) }
      else
        @neighborhoods.include?(GeographicArea.normalize_component(location.fetch(:neighborhood)))
      end
    end

    def fixture_property(host, name, area, checkout)
      latitude, longitude = POINTS.fetch(area)
      matches = host.properties.where(name: [name, "#{LABEL} #{name}"]).to_a
      raise Conflict, "Multiple properties match #{name} for #{host.email}." if matches.size > 1

      property = matches.first || host.properties.build(name: name).tap do |record|
        record.assign_attributes(
          **location(area), postal_code: "20000000", street: "Rua Fictícia #{name}",
                            street_number: "42", use_structured_address: true, notes: LABEL,
                            area_latitude: latitude, area_longitude: longitude,
                            area_coordinate_source: AreaLocated::DEMO_SOURCE, check_out_minute: checkout * 60
        )
      end
      if property.notes == LABEL && property.neighborhood == area
        property.name = name
        return property
      end

      raise Conflict, "Property identity or service area changed for #{name}."
    end

    def partner_property(number, fallback, name, area)
      host = User.find_by(email: "rev02-host-#{number}@sabai.test", role: :host,
                          name: DemoReviewDataset::HOST_NAMES.fetch(number - 1))
      rev_property = host&.properties&.find_by(name: "REV-02 Apartment #{number}", notes: DemoReviewDataset::PROPERTY_NOTE)
      owner = rev_property&.user || fallback
      existing = [owner, fallback].uniq.filter_map do |candidate|
        candidate.properties.find_by(name: [name, "#{LABEL} #{name}"])
      end.first
      return fixture_property(existing.user, name, existing.neighborhood, 8) if existing && serves?(existing)
      raise Conflict, "Previously created partner location #{name} is outside Fabio's service areas." if existing

      point = POINTS[rev_property.neighborhood] if rev_property
      return rev_property if point && serves?(rev_property) && Area.distance_km(POINTS.fetch(area), point) <= 3

      fixture_property(owner, name, area, 8)
    end
  end
end
