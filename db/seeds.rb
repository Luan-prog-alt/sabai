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

if Booking.exists?(property: properties)
  puts "Bookings de exemplo já existem: nada a criar."
else
  carla, diego, elisa, fabio = cleaners
  copacabana, ipanema, botafogo = properties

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

puts "Hosts: #{hosts.size} | Cleaners: #{cleaners.size} | Properties: #{properties.size}"
puts "Bookings: #{Booking.where(property: properties).group(:status).count}"
puts "Demo: #{alex.name} (host) | #{maria.name} (cleaner) | #{sunset_loft.name} | " \
     "bookings: #{sunset_loft.bookings.group(:status).count} | " \
     "open jobs: #{JobPost.open.upcoming.where(property: sunset_loft).count}"
