module AreaTestHelpers
  COPACABANA = [-22.972, -43.185].freeze
  LEBLON = [-22.984, -43.223].freeze

  # Troca a busca no mapa por uma resposta fixa e devolve os nomes que foram consultados.
  def with_area_locator(result)
    original = Area.method(:locate)
    names = []
    Area.define_singleton_method(:locate) do |name|
      names << name
      result
    end
    yield names
  ensure
    Area.define_singleton_method(:locate, original)
  end

  def place(record, point)
    record.update!(area_latitude: point[0], area_longitude: point[1])
    record
  end
end
