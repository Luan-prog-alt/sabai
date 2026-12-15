# This file should ensure the existence of records required to run the application in every environment (production,
# development, test). The code here should be idempotent so that it can be executed at any point in every environment.
# The data can then be loaded with the bin/rails db:seed command (or created alongside the database with db:setup).
#
# Example:
#
#   ["Action", "Comedy", "Drama", "Horror"].each do |genre_name|
#     MovieGenre.find_or_create_by!(name: genre_name)
#   end

(1..4).each do |number|
  email = ENV.fetch("SABAI_ADMIN_#{number}_EMAIL", nil)
  password = ENV.fetch("SABAI_ADMIN_#{number}_PASSWORD", nil)
  next if email.blank? && password.blank?
  raise ArgumentError, "Both email and password are required for admin #{number}" if email.blank? || password.blank?

  admin = User.find_or_initialize_by(email: email)
  admin.assign_attributes(role: :admin, name: admin.name.presence || "Sabai Admin #{number}", password: password)
  admin.save!
end
demo_password = ENV.fetch("SABAI_DEMO_PASSWORD", nil)

if demo_password.blank?
  puts "SABAI_DEMO_PASSWORD não definida: dados de exemplo ignorados."
  return
end

hosts = [
  { email: "ana.host@sabai.test", name: "Ana Souza" },
  { email: "bruno.host@sabai.test", name: "Bruno Lima" }
].map do |attrs|
  User.find_or_create_by!(email: attrs[:email]) do |user|
    user.role = :host
    user.name = attrs[:name]
    user.password = demo_password
  end
end

# Ponto aproximado (centro) de cada bairro dos seeds, para a distância entre cleaner e imóvel.
# Fica gravado aqui para o seed não depender da API de mapas. É dado público do bairro, nunca de
# um endereço. A procedência distingue estes pontos de coordenadas legadas sem fonte conhecida.
area_points = {
  "Copacabana" => [-22.972, -43.185], "Ipanema" => [-22.984, -43.203], "Botafogo" => [-22.951, -43.184],
  "Leblon" => [-22.984, -43.223], "Centro" => [-22.906, -43.177]
}
assign_area = lambda do |record|
  latitude, longitude = area_points[record.area_name]
  if latitude && !(record.is_a?(Property) && record.structured_address?)
    record.assign_attributes(area_latitude: latitude, area_longitude: longitude, area_coordinate_source: AreaLocated::DEMO_SOURCE)
  end
  record
end
# Registros que já existiam ganham o ponto na próxima rodada do seed.
save_area = ->(record) { assign_area.call(record).tap { |located| located.save! if located.changed? } }

cleaners = [
  { email: "carla.cleaner@sabai.test", name: "Carla Mendes", price: 150,
    bio: "Five years cleaning short-term rentals.", neighborhoods: "Copacabana, Ipanema" },
  { email: "diego.cleaner@sabai.test", name: "Diego Alves", price: 120,
    bio: "Fast turnovers between guests.", neighborhoods: "Botafogo, Flamengo" },
  { email: "elisa.cleaner@sabai.test", name: "Elisa Rocha", price: 180,
    bio: "Deep cleaning and linen care.", neighborhoods: "Leblon, Ipanema" },
  { email: "fabio.cleaner@sabai.test", name: "Fabio Nunes", price: 100,
    bio: "Available on weekends and holidays.", neighborhoods: "Centro, Lapa" }
].map do |attrs|
  cleaner = User.find_or_create_by!(email: attrs[:email]) do |user|
    user.role = :cleaner
    user.name = attrs[:name]
    user.password = demo_password
    user.price_per_cleaning = attrs[:price]
    user.bio = attrs[:bio]
    user.neighborhoods = attrs[:neighborhoods]
    assign_area.call(user)
  end
  save_area.call(cleaner)

  (0..6).each do |wday|
    cleaner.availabilities.find_or_create_by!(wday: wday) do |availability|
      availability.starts_at = "08:00"
      availability.ends_at = "18:00"
    end
  end

  cleaner
end

ana, bruno = hosts

properties = [
  { host: ana, name: "Copacabana Studio", address: "Rua Exemplo, 100, ap 301",
    neighborhood: "Copacabana", bedrooms: 1, bathrooms: 1,
    access_instructions: "Key in the lockbox next to the door." },
  { host: ana, name: "Ipanema Two Bedroom", address: "Rua Modelo, 250, ap 502",
    neighborhood: "Ipanema", bedrooms: 2, bathrooms: 2,
    access_instructions: "Doorman hands over the key." },
  { host: bruno, name: "Botafogo Loft", address: "Rua Teste, 75, ap 804",
    neighborhood: "Botafogo", bedrooms: 1, bathrooms: 1,
    access_instructions: "Smart lock, code sent on the day." }
].map do |attrs|
  property = attrs[:host].properties.find_or_create_by!(name: attrs[:name]) do |new_property|
    new_property.address = attrs[:address]
    new_property.neighborhood = attrs[:neighborhood]
    new_property.bedrooms = attrs[:bedrooms]
    new_property.bathrooms = attrs[:bathrooms]
    new_property.access_instructions = attrs[:access_instructions]
    assign_area.call(new_property)
  end
  save_area.call(property)
end

# Populate a fictional historical cleaning without changing any existing booking.
finish_in_the_past = lambda do |booking, starts_at|
  booking.accept!
  ends_at = starts_at + (booking.ends_at - booking.starts_at)
  completed_at = ScheduleClock.instant(ends_at)
  booking.update!(
    status: :completed, completion_method: :manual, starts_at: starts_at, ends_at: ends_at,
    started_at: ScheduleClock.instant(starts_at), completed_at: completed_at
  )
  booking.tasks.update_all(done: true, completed_at: completed_at)
  booking
end

carla, diego, elisa, fabio = cleaners
copacabana, ipanema, botafogo = properties

if Booking.exists?(property: properties)
  puts "Bookings de exemplo já existem: nada a criar."
else
  request = lambda do |property, cleaner, days_from_today, note|
    starts_at = (ScheduleClock.today + days_from_today.days).in_time_zone + 10.hours
    Booking.request!(
      host: property.user, cleaner: cleaner, property: property,
      attributes: { starts_at: starts_at, ends_at: starts_at + 3.hours, note: note }
    )
  end

  request.call(copacabana, carla, 1, "Waiting for the cleaner to answer.")
  request.call(ipanema, diego, 2, "Guests arrive at 4pm.").accept!
  request.call(botafogo, elisa, 3, "Cleaner could not make it.").decline!
  request.call(copacabana, fabio, 4, "Guest cancelled the stay.").cancel!

  # Confirm a future slot before moving the fictional in-progress cleaning to the current time.
  in_progress = request.call(ipanema, carla, 6, "Cleaning happening today.")
  in_progress.accept!
  started_now = ScheduleClock.now
  in_progress.update_columns(starts_at: started_now, ends_at: started_now + 3.hours)
  in_progress.start!

  completed = request.call(botafogo, diego, 5, "Checkout cleaning.")
  finish_in_the_past.call(completed, completed.starts_at - 7.days)
end

# História da demo (docs/PRODUCT.md, seção 4): Alex é o host, Maria é a cleaner
# e o Sunset Loft é o imóvel. Os dois já têm uma limpeza concluída e avaliada,
# e a agenda da Maria fica livre para o pedido feito ao vivo.
alex = User.find_or_create_by!(email: "alex.host@sabai.test") do |user|
  user.role = :host
  user.name = "Alex Rivera"
  user.password = demo_password
end

maria = User.find_or_create_by!(email: "maria.cleaner@sabai.test") do |user|
  user.role = :cleaner
  user.name = "Maria Santos"
  user.password = demo_password
  user.price_per_cleaning = 95
  user.bio = "Eight years preparing rentals for the next guest. Hotel-style beds and spotless bathrooms."
  user.neighborhoods = "Leblon, Ipanema"
  assign_area.call(user)
end
save_area.call(maria)

(0..6).each do |wday|
  maria.availabilities.find_or_create_by!(wday: wday) do |availability|
    availability.starts_at = "08:00"
    availability.ends_at = "18:00"
  end
end

sunset_loft = alex.properties.find_or_create_by!(name: "Sunset Loft") do |property|
  property.address = "Rua Ficticia, 12, ap 701"
  property.neighborhood = "Leblon"
  property.bedrooms = 2
  property.bathrooms = 1
  property.notes = "Fresh linens are in the hallway closet. Please water the balcony plants."
  property.access_instructions = "Lockbox by the service door. The code is sent on the day."
  assign_area.call(property)
end
save_area.call(sunset_loft)

if sunset_loft.bookings.exists?
  puts "História da demo já existe: nada a criar."
else
  last_week = (ScheduleClock.today - 7.days).in_time_zone + 11.hours
  placeholder = last_week + 14.days
  first_cleaning = Booking.request!(
    host: alex, cleaner: maria, property: sunset_loft,
    attributes: { starts_at: placeholder, ends_at: placeholder + 2.hours, note: "First cleaning with Maria." }
  )
  finish_in_the_past.call(first_cleaning, last_week)
  first_cleaning.create_review!(rating: 5, comment: "Spotless, and the towels were folded just right.")
end

# Optional historical cleanings for the ratings demo. The regular demo stays as it is.
if Rails.env.local? && ENV["SABAI_DEMO_REVIEWS"] == "1"
  demo_reviews = [
    [copacabana, carla, 5, "The studio was spotless and ready for check-in."],
    [botafogo, diego, 4, "Quick turnover and fresh linens throughout."],
    [ipanema, elisa, 5, "The kitchen and bathrooms looked great."]
  ]

  starts_at = (ScheduleClock.today - 14.days).in_time_zone + 11.hours
  ends_at = starts_at + 2.hours
  completed_at = ScheduleClock.instant(ends_at)
  # As with the other historical fixtures, satisfy the creation window before setting the historical dates.
  placeholder = starts_at + 28.days
  placeholder_ends_at = placeholder + 2.hours

  demo_reviews.each do |property, cleaner, rating, comment|
    property.with_lock do
      note = "Ratings demo: historical cleaning."
      next if property.bookings.exists?(cleaner: cleaner, note: note)
      next unless User.available_for(placeholder, placeholder_ends_at).with_complete_cleaner_profile.exists?(cleaner.id)

      booking = property.bookings.create!(
        cleaner: cleaner, note: note, status: :completed, completion_method: :manual,
        starts_at: placeholder, ends_at: placeholder_ends_at
      )
      booking.update!(starts_at: starts_at, ends_at: ends_at,
                      started_at: ScheduleClock.instant(starts_at), completed_at: completed_at)
      booking.tasks.update_all(done: true, completed_at: completed_at)
      booking.create_review!(rating: rating, comment: comment)
    end
  end
end

# Conversa de exemplo na limpeza aceita: mostra o chat aberto entre o host e a cleaner.
chatting = Booking.accepted.where(property: properties).order(:created_at).first
if chatting.nil? || chatting.messages.exists?
  puts "Conversa de exemplo já existe ou não há limpeza aceita: nada a criar."
else
  chatting.messages.create!(sender: chatting.host, body: "Hi! The guests leave at noon, so you can come any time after that.")
  chatting.messages.create!(sender: chatting.cleaner, body: "Perfect. Should I change the bed linen as well?")
  chatting.messages.create!(sender: chatting.host, body: "Yes, please. Clean sets are in the hallway closet.")
end

# Ticket de exemplo: o Alex pergunta algo à plataforma, para a fila do admin não nascer vazia.
if alex.support_tickets.exists?
  puts "Ticket de exemplo já existe: nada a criar."
else
  ticket = SupportTicket.open_for(alex, category: "question", subject: "Can I change the time of a cleaning?",
                                        body: "A guest asked for a later checkout. Can I move an accepted cleaning?")
  raise ticket.errors.full_messages.to_sentence unless ticket.persisted?
end

# Mural de vagas: uma vaga aberta no Sunset Loft, já com uma candidata,
# para a Maria encontrar em "Find jobs" e o Alex escolher.
if JobPost.open.upcoming.exists?(property: sunset_loft)
  puts "Vaga aberta da demo já existe: nada a criar."
else
  next_week = (ScheduleClock.today + 7.days).in_time_zone + 11.hours
  job_post = JobPost.create!(
    property: sunset_loft, starts_at: next_week, ends_at: next_week + 2.hours,
    suggested_price: 100, note: "Checkout cleaning before the next guests arrive."
  )
  elisa = cleaners.find { |cleaner| cleaner.email == "elisa.cleaner@sabai.test" }
  JobApplication.submit!(
    job_post: job_post, cleaner: elisa, proposed_price: 110,
    message: "I can bring my own linen kit."
  )
end

# Cleaners no entorno de cada imóvel cadastrado, inclusive os que o time cadastrou à mão: cinco por
# imóvel, para os mapas e as listas terem volume. Cada um recebe um ponto fictício perto do centro
# do bairro do imóvel ou, na falta dele, da cidade (nunca de um endereço), se candidata a uma vaga aberta do imóvel,
# e dois deles já têm um pedido de limpeza pendente feito pelo host.
nearby_profiles = [
  { first: "Paula", price: 110, bio: "Turnover cleanings with hotel-style beds." },
  { first: "Renato", price: 125, bio: "Kitchens and bathrooms are my specialty." },
  { first: "Simone", price: 140, bio: "Ten years of experience with vacation rentals." },
  { first: "Tiago", price: 105, bio: "Quick same-day turnovers between guests." },
  { first: "Vera", price: 160, bio: "Deep cleaning, laundry and restocking." }
]
nearby_surnames = %w[Araujo Barros Cardoso Duarte Esteves Farias Gouveia Henriques Ibarra Jardim Lacerda Moraes]
# Deslocamento em graus (latitude, longitude): de 400 m a 700 m do centro da área, antes da escala por imóvel.
nearby_offsets = [[0.004, 0.001], [-0.003, 0.004], [0.001, -0.005], [-0.005, -0.002], [0.003, 0.005]]
day_at = ->(days, hour) { (ScheduleClock.today + days.days).in_time_zone + hour.hours }
seed_host = ->(user) { user.email.end_with?("@sabai.test") }
# Em produção os imóveis cadastrados à mão são de pessoas reais: o seed não cria vaga, candidatura nem
# pedido em nome delas. Fora de produção eles ganham volume, como antes. SABAI_SEED_REAL_PROPERTIES
# ("true" ou "false") troca o padrão de qualquer ambiente.
seed_real_properties = ENV.fetch("SABAI_SEED_REAL_PROPERTIES", (!Rails.env.production?).to_s) == "true"

# Centro da área do imóvel. A tabela de bairros dos seeds só vale para imóvel do Rio ou sem cidade.
# Imóvel cadastrado à mão com cidade, estado e país tem o bairro (nunca o endereço) procurado no mapa;
# se o mapa não conhece o bairro, vale o centro da cidade, o mesmo ponto em que o mapa do host se
# centra. O resultado é arredondado a ~1 km, só posiciona cleaners fictícios e não é gravado no imóvel.
# Sem cidade não há consulta: só o nome do bairro poderia casar com um lugar de outro país.
area_center = lambda do |property|
  next property.area_point if property.area_point

  known = area_points[property.area_name] if property.city.blank? || property.city.casecmp?("Rio de Janeiro")
  next known if known
  next if [property.city, property.state, property.country_code].any?(&:blank?)

  location = MapboxGeocoder.locate(property, exact: false)
  location[:coordinates].reverse.map { |degree| degree.round(2) } if location
end

nearby_total = 0
nearby_skipped = []
Property.includes(:user).order(:created_at, :id).each_with_index do |property, index|
  # Os imóveis que só povoam o mapa (db/seeds/map_population.rb) não ganham cleaners do entorno.
  next if property.user.email.match?(/\Amap-host-\d+@sabai\.test\z/)
  next unless seed_real_properties || seed_host.call(property.user)

  latitude, longitude = area_center.call(property) if property.user.host?
  unless latitude
    nearby_skipped << property.name
    next
  end

  # Imóveis do mesmo bairro partem do mesmo centro: a escala por imóvel separa os pins.
  scale = 1 + (0.07 * (index % 12))
  nearby = nearby_profiles.each_with_index.map do |profile, position|
    cleaner = User.find_or_create_by!(email: "nearby-#{property.id}-#{position + 1}@sabai.test") do |user|
      user.role = :cleaner
      user.name = "#{profile[:first]} #{nearby_surnames[index % nearby_surnames.size]}"
      # A senha da demo só vale para imóveis dos seeds. No imóvel de um host de verdade, ninguém
      # entra como esse cleaner: aceitar o pedido mostraria o endereço real.
      user.password = seed_host.call(property.user) ? demo_password : SecureRandom.base58(32)
      user.price_per_cleaning = profile[:price]
      user.bio = profile[:bio]
      user.neighborhoods = property.area_name
    end
    north, east = nearby_offsets[position]
    cleaner.assign_attributes(area_latitude: (latitude + (north * scale)).round(4),
                              area_longitude: (longitude + (east * scale)).round(4),
                              area_coordinate_source: AreaLocated::DEMO_SOURCE)
    cleaner.save! if cleaner.changed?
    (0..6).each do |wday|
      cleaner.availabilities.find_or_create_by!(wday: wday) do |availability|
        availability.starts_at = "08:00"
        availability.ends_at = "18:00"
      end
    end
    cleaner
  end
  nearby_total += nearby.size
  upcoming_jobs = JobPost.upcoming.where(property: property)

  # Vaga com as candidaturas. Enquanto houver candidatura viva deles numa vaga futura, nada muda.
  unless JobApplication.where(cleaner: nearby, status: %i[pending accepted], job_post: upcoming_jobs).exists?
    job_post = upcoming_jobs.open.order(:starts_at).find { |job| nearby.all? { |cleaner| job.fits?(cleaner) } }
    job_post ||= JobPost.create!(
      property: property, starts_at: day_at.call(9 + (index % 3), 11), ends_at: day_at.call(9 + (index % 3), 13),
      suggested_price: 120, note: "Turnover cleaning between two stays."
    )
    nearby.each do |cleaner|
      JobApplication.submit!(job_post: job_post, cleaner: cleaner, proposed_price: cleaner.price_per_cleaning.to_i)
    rescue ActiveRecord::RecordInvalid => e
      puts "Candidatura não criada em #{property.name}: #{e.record.errors.full_messages.to_sentence}"
    end
  end

  # Pedidos pendentes, longe dos próximos 7 dias em que a demo faz um pedido ao vivo.
  nearby.first(2).each_with_index do |cleaner, position|
    next if Booking.where(property: property, cleaner: cleaner, status: Booking::ACTIVE_STATUSES)
                   .exists?(["starts_at > ?", ScheduleClock.now])

    Booking.request!(
      host: property.user, cleaner: cleaner, property: property,
      attributes: { starts_at: day_at.call(12 + position, 14), ends_at: day_at.call(12 + position, 16),
                    note: "Regular cleaning. Please confirm if the time works." }
    )
  rescue ActiveRecord::RecordInvalid => e
    puts "Pedido não criado em #{property.name}: #{e.record.errors.full_messages.to_sentence}"
  end
end
puts "Cleaners do entorno: #{nearby_total}"
if nearby_skipped.any?
  puts "Sem ponto de área (sem cidade, mapa indisponível ou sem resultado), sem cleaners do entorno: " \
       "#{nearby_skipped.to_sentence}"
end

load Rails.root.join("db/seeds/map_population.rb")

puts "Hosts: #{hosts.size} | Cleaners: #{cleaners.size} | Properties: #{properties.size}"
puts "Bookings: #{Booking.where(property: properties).group(:status).count}"
puts "Demo: #{alex.name} (host) | #{maria.name} (cleaner) | #{sunset_loft.name} | " \
     "bookings: #{sunset_loft.bookings.group(:status).count} | " \
     "open jobs: #{JobPost.open.upcoming.where(property: sunset_loft).count}"
