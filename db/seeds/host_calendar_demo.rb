abort "Execute o seed do calendário em um banco local de desenvolvimento ou teste." unless Rails.env.local?

host = User.host.find_by!(email: "ana.host@sabai.test")
demo_properties = host.properties
studio = demo_properties.find_by!(name: "Copacabana Studio", address: "Rua Exemplo, 100, ap 301")
apartment = demo_properties.find_by!(name: "Ipanema Two Bedroom", address: "Rua Modelo, 250, ap 502")

# Use the same wall-clock representation as the existing booking seed.
at = ->(date, minute) { date.in_time_zone + minute.minutes }
create_stay = lambda do |property, key, check_in, check_out|
  reservations = property.reservations
  next if reservations.exists?(check_in_at: check_in, check_out_at: check_out)

  reservations.find_or_create_by!(demo_key: key) do |reservation|
    reservation.check_in_at = check_in
    reservation.check_out_at = check_out
  end
end

Reservation.transaction do
  # Serialize runs without updating the demo properties or their bookings.
  locked_properties = demo_properties.where(id: [studio.id, apartment.id]).order(:id).lock.index_by(&:id)
  studio = locked_properties.fetch(studio.id)
  apartment = locked_properties.fetch(apartment.id)

  departing = studio.reservations.find_by(source: "demo", demo_key: "turnover-sufficient")
  arriving = studio.reservations.find_by(source: "demo", demo_key: "turnover-conflict")
  if departing && arriving
    date = departing.check_out_at.to_date
    if departing.check_out_at == at.call(date, 720) && arriving.check_in_at == at.call(date, 540)
      checkout = at.call(date, 780)
      checkin = at.call(date, 900)
      others = studio.reservations.where.not(id: [departing.id, arriving.id])
      duplicate_checkout = others.where(check_in_at: departing.check_in_at, check_out_at: checkout)
      duplicate_checkin = others.where(check_in_at: checkin, check_out_at: arriving.check_out_at)
      if duplicate_checkout.or(duplicate_checkin).exists?
        raise "A atualização do turnover duplicaria uma reserva existente."
      end

      departing.update!(check_out_at: checkout)
      arriving.update!(check_in_at: checkin)
    end
  end

  unless apartment.reservations.exists?(demo_key: "confirmed-cleaning")
    cleaner = User.cleaner.find_by!(email: "diego.cleaner@sabai.test")
    cleaning = apartment.bookings.where(status: Booking::CONFIRMED_STATUSES, cleaner: cleaner,
                                        note: "Guests arrive at 4pm.").sole
    check_in = at.call(cleaning.starts_at.to_date - 2, apartment.check_in_minute)
    create_stay.call(apartment, "confirmed-cleaning", check_in, cleaning.starts_at - 30.minutes)
  end

  # Keep the independent stays after any existing occupancy or confirmed cleanings.
  occupied_until = [studio, apartment].flat_map do |property|
    [property.bookings.where(status: Booking::CONFIRMED_STATUSES).maximum(:ends_at),
     property.reservations.where(demo_key: nil).maximum(:check_out_at)]
  end.compact.max
  start = [ScheduleClock.today, occupied_until&.to_date].compact.max + 1

  create_stay.call(studio, "multi-day", at.call(start, 900), at.call(start + 3, 660))
  create_stay.call(apartment, "parallel-stay", at.call(start + 1, 900), at.call(start + 5, 660))
  create_stay.call(studio, "turnover-sufficient", at.call(start + 3, 900), at.call(start + 7, 780))
  create_stay.call(studio, "turnover-conflict", at.call(start + 7, 900), at.call(start + 9, 660))
  create_stay.call(apartment, "same-day-stay", at.call(start + 6, 540), at.call(start + 6, 660))
end

puts "Reservas de demonstração do calendário disponíveis em Copacabana Studio e Ipanema Two Bedroom."
