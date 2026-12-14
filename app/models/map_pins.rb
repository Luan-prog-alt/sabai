# Pins dos mapas com vários pontos: imóveis (host) e cleaners.
# O mapa público da landing recebe só contagens por célula de ~1 km, sem nome nem identificador,
# e lê apenas a população fictícia criada para ele pelos seeds.
# Usa só o ponto aproximado do bairro (area_point), arredondado. Endereço e coordenada exata
# de um imóvel nunca passam por aqui, e o cleaner não tem endereço no sistema.
class MapPins
  RADIUS_KM = 4
  LIMIT = 40
  DECIMALS = 3
  APPROXIMATE = "approximate_neighborhood".freeze
  # Mapa público: cada célula tem cerca de 1 km de lado, e a resposta tem um teto de células por tipo.
  PUBLIC_DECIMALS = 2
  PUBLIC_LIMIT = 150
  PUBLIC_KINDS = %w[host cleaner].freeze
  # As contas fictícias de db/seeds/map_population.rb. O mapa público só lê estas: nenhuma conta de
  # verdade entra, nem os cleaners de demonstração criados em volta de um imóvel cadastrado à mão,
  # que mostrariam o bairro desse imóvel. Pôr dado real neste mapa é decisão do time e pede, no
  # mínimo, uma contagem mínima por célula.
  PUBLIC_POPULATION = { "host" => "map-host-%@sabai.test", "cleaner" => "map-cleaner-%@sabai.test" }.freeze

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

  # Mapa da landing, para quem não tem conta: quantos imóveis e quantos cleaners há em cada célula.
  # Só entra a população fictícia do mapa (PUBLIC_POPULATION), com ponto de bairro (area_point).
  # Sai o centro da célula e a contagem: nenhum nome, e-mail, id, preço ou endereço.
  # `audience` é o perfil que o chat sugeriu: um host vê cleaners, um cleaner vê imóveis, e sem perfil os dois.
  def self.public_overview(audience = nil)
    kinds = { "host" => %w[cleaner], "cleaner" => %w[host] }.fetch(audience, PUBLIC_KINDS)
    pins = kinds.flat_map { |kind| public_cells(kind, public_scope(kind)) }
    { pins: pins, kinds: kinds, precision: APPROXIMATE }
  end

  def self.public_scope(kind)
    people = User.where(role: kind).where("users.email LIKE ?", PUBLIC_POPULATION.fetch(kind))
    scope = kind == "host" ? Property.joins(:user).merge(people) : people.with_complete_cleaner_profile
    scope.where(area_coordinate_source: AreaLocated::DEMO_SOURCE)
         .where.not(area_latitude: nil).where.not(area_longitude: nil)
  end

  # As células mais cheias primeiro, para o teto cortar as menos representativas.
  def self.public_cells(kind, scope)
    counted = scope.pluck(:area_latitude, :area_longitude)
                   .map { |latitude, longitude| [longitude.round(PUBLIC_DECIMALS), latitude.round(PUBLIC_DECIMALS)] }
                   .tally
    counted.sort_by { |cell, count| [-count, cell] }.first(PUBLIC_LIMIT)
           .map { |cell, count| { kind: kind, coordinates: cell, count: count } }
  end

  def self.approximate(coordinates)
    { coordinates: coordinates, precision: APPROXIMATE } if coordinates
  end

  def self.pin(kind, record, label)
    coordinates = point(record)
    { kind: kind, coordinates: coordinates, label: label.to_s } if coordinates
  end

  private_class_method :approximate, :pin, :public_scope, :public_cells
end
