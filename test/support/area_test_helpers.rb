module AreaTestHelpers
  COPACABANA = [-22.972, -43.185].freeze
  LEBLON = [-22.984, -43.223].freeze

  def with_map_lookup(replacement)
    original = MapboxGeocoder.method(:locate)
    MapboxGeocoder.define_singleton_method(:locate, &replacement)
    yield
  ensure
    MapboxGeocoder.define_singleton_method(:locate, original)
  end

  def place(record, point)
    record.update!(area_latitude: point[0], area_longitude: point[1], area_coordinate_source: AreaLocated::DEMO_SOURCE)
    record
  end
end
