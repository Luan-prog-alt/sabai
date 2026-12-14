# População fictícia para os mapas terem volume: 100 hosts, cada um com um imóvel, e 200 cleaners,
# espalhados por bairros do Rio. Tudo inventado: nomes, endereços ("Rua Exemplo") e pontos, que são o
# centro público do bairro com um deslocamento fixo, nunca um endereço.
# Ninguém entra nessas contas: a senha é aleatória e não é guardada em lugar nenhum.
# Só aparecem no mapa público da landing (MapPins.public_overview). Os cleaners ficam desativados e sem
# disponibilidade semanal: não entram nas listas nem nos mapas de quem está logado e não recebem pedidos.
# Sem fotos: o mapa público não mostra imagem, e cada foto seria um envio ao Cloudinary em desenvolvimento
# e em produção.
# Rodar de novo não duplica nada.
map_areas = {
  "Copacabana" => [-22.972, -43.185], "Ipanema" => [-22.984, -43.203], "Leblon" => [-22.984, -43.223],
  "Botafogo" => [-22.951, -43.184], "Flamengo" => [-22.933, -43.176], "Laranjeiras" => [-22.934, -43.188],
  "Centro" => [-22.906, -43.177], "Lapa" => [-22.913, -43.181], "Santa Teresa" => [-22.921, -43.189],
  "Tijuca" => [-22.925, -43.235], "Vila Isabel" => [-22.916, -43.248], "Maracana" => [-22.912, -43.229],
  "Gavea" => [-22.979, -43.233], "Jardim Botanico" => [-22.966, -43.221], "Humaita" => [-22.955, -43.198],
  "Urca" => [-22.951, -43.166], "Leme" => [-22.962, -43.169], "Barra da Tijuca" => [-23.000, -43.365],
  "Recreio" => [-23.018, -43.463], "Meier" => [-22.902, -43.279]
}.to_a
first_names = %w[Alice Bento Clara Davi Elena Felipe Gabi Hugo Iris Joao Karen Lucas Marta Nilo Olga Pedro
                 Quiteria Rafael Sofia Tomas Ursula Vitor Wanda Xavier Yara Zeca]
surnames = %w[Almeida Batista Campos Dias Evangelista Freitas Guimaraes Horta Lima Macedo Neves Oliveira
              Pacheco Queiroz Ramos Siqueira Teixeira Vasconcelos]
bios = ["Turnover cleanings between guests.", "Kitchens, bathrooms and fresh linen.",
        "Weekend and holiday cleanings.", "Deep cleaning and restocking."]
# Deslocamento fixo por posição, até uns 900 m do centro do bairro, para os pins não caírem no mesmo ponto.
spread = lambda do |index|
  angle = index * 2.399963
  radius = 0.002 + (0.0006 * (index % 11))
  [(Math.sin(angle) * radius).round(4), (Math.cos(angle) * radius).round(4)]
end
# O bairro do ponto é o mesmo que o registro declara; só o deslocamento muda de um registro para outro.
place = lambda do |record, area_index, spread_index|
  latitude, longitude = map_areas[area_index % map_areas.size].last
  north, east = spread.call(spread_index)
  record.assign_attributes(area_latitude: latitude + north, area_longitude: longitude + east,
                           area_coordinate_source: AreaLocated::DEMO_SOURCE)
  record.save! if record.changed?
end
person = lambda do |index|
  "#{first_names[index % first_names.size]} #{surnames[((index / first_names.size) + index) % surnames.size]}"
end

100.times do |index|
  area = map_areas[index % map_areas.size].first
  host = User.find_or_create_by!(email: "map-host-#{index + 1}@sabai.test") do |user|
    user.role = :host
    user.name = person.call(index)
    user.password = SecureRandom.base58(32)
  end
  # O cadastro público aceita qualquer e-mail: uma conta de outro perfil com este endereço não vira host do mapa.
  raise "#{host.email} existe e não é host: o seed do mapa não mexe nela." unless host.host?

  property = host.properties.find_or_create_by!(name: "#{area} Stay #{index + 1}") do |new_property|
    new_property.address = "Rua Exemplo, #{100 + index}"
    new_property.neighborhood = area
    new_property.bedrooms = 1 + (index % 3)
    new_property.bathrooms = 1 + (index % 2)
  end
  place.call(property, index, index)
end

200.times do |index|
  area = map_areas[index % map_areas.size].first
  cleaner = User.find_or_create_by!(email: "map-cleaner-#{index + 1}@sabai.test") do |user|
    user.role = :cleaner
    user.name = person.call(index + 7)
    user.password = SecureRandom.base58(32)
    user.price_per_cleaning = 100 + (10 * (index % 9))
    user.bio = bios[index % bios.size]
    user.neighborhoods = area
    user.active = false
  end
  raise "#{cleaner.email} existe e não é cleaner: o seed do mapa não mexe nela." unless cleaner.cleaner?

  # Também para as contas criadas antes de esta regra existir.
  cleaner.active = false
  place.call(cleaner, index, index + 3)
end

puts "Mapa: #{User.where('email LIKE ?', 'map-host-%@sabai.test').count} hosts e " \
     "#{User.where('email LIKE ?', 'map-cleaner-%@sabai.test').count} cleaners fictícios"
