# Pins dos mapas com vários pontos: imóveis (host) e cleaners.
# Usa só o ponto aproximado do bairro (area_point), arredondado. Endereço e coordenada exata
# de um imóvel nunca passam por aqui, e o cleaner não tem endereço no sistema.
class MapPins
  RADIUS_KM = 4
  LIMIT = 40
  DECIMALS = 3
  APPROXIMATE = "approximate_neighborhood".freeze

  # [longitude, latitude], na ordem que o mapa espera. nil para quem não tem ponto de bairro.
  def self.point(record)
    latitude, longitude = record&.area_point
    [longitude.round(DECIMALS), latitude.round(DECIMALS)] if latitude && longitude
  end

  # Mapa do host: o imóvel dele no centro e os cleaners do entorno.
  # `location` é o que o geocoder devolveu; sem ele, vale o ponto de bairro do imóvel.
  def self.around_property(property, location:, cleaners:)
    center = location || approximate(point(property))
    return {} unless center

    # A distância parte do ponto de bairro do imóvel; o geocoder pode devolver o centro da cidade.
    origin = property.area_point || center[:coordinates].reverse
    nearby = cleaners.filter_map { |cleaner| [Area.distance_km(origin, cleaner.area_point), cleaner] if point(cleaner) }
    pins = nearby.select { |distance, _| distance <= RADIUS_KM }.sort_by(&:first).first(LIMIT)
                 .map { |_, cleaner| pin("cleaner", cleaner, cleaner.name) }
    center.merge(marker: "host", pins: pins)
  end

  # Mapa do cleaner: ele no centro e os bairros das vagas abertas. O bloco dá o título público da vaga.
  def self.open_jobs(job_posts, cleaner:)
    pins = job_posts.filter_map { |job_post| pin("host", job_post.property, yield(job_post)) }
    own = point(cleaner)
    center = approximate(own || pins.first&.fetch(:coordinates))
    return {} unless center

    center.merge(marker: own ? "cleaner" : nil, pins: pins)
  end

  def self.approximate(coordinates)
    { coordinates: coordinates, precision: APPROXIMATE } if coordinates
  end

  def self.pin(kind, record, label)
    coordinates = point(record)
    { kind: kind, coordinates: coordinates, label: label.to_s } if coordinates
  end

  private_class_method :approximate, :pin
end
