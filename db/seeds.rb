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
  end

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
  attrs[:host].properties.find_or_create_by!(name: attrs[:name]) do |property|
    property.address = attrs[:address]
    property.neighborhood = attrs[:neighborhood]
    property.bedrooms = attrs[:bedrooms]
    property.bathrooms = attrs[:bathrooms]
    property.access_instructions = attrs[:access_instructions]
  end
end

if Booking.exists?(property: properties)
  puts "Bookings de exemplo já existem: nada a criar."
else
  carla, diego, elisa, fabio = cleaners
  copacabana, ipanema, botafogo = properties

  request = lambda do |property, cleaner, days_from_today, note|
    starts_at = (Time.zone.today + days_from_today.days).in_time_zone + 10.hours
    Booking.request!(
      host: property.user, cleaner: cleaner, property: property,
      attributes: { starts_at: starts_at, ends_at: starts_at + 3.hours, note: note }
    )
  end

  request.call(copacabana, carla, 1, "Waiting for the cleaner to answer.")
  request.call(ipanema, diego, 2, "Guests arrive at 4pm.").accept!
  request.call(botafogo, elisa, 3, "Cleaner could not make it.").decline!
  request.call(copacabana, fabio, 4, "Guest cancelled the stay.").cancel!

  in_progress = request.call(ipanema, carla, 0, "Cleaning happening today.")
  in_progress.accept!
  in_progress.start!

  completed = request.call(botafogo, diego, -2, "Checkout cleaning.")
  completed.accept!
  completed.start!
  completed.tasks.each(&:complete!)
  completed.complete!
end

puts "Hosts: #{hosts.size} | Cleaners: #{cleaners.size} | Properties: #{properties.size}"
puts "Bookings: #{Booking.where(property: properties).group(:status).count}"
