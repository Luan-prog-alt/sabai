# Números da visão geral do admin. Recebe relações já filtradas pelas policies
# e conta direto no banco a cada visita, sem valor fixo.
class PlatformOverview
  def initialize(users:, properties:, bookings:)
    @users = users
    @properties = properties
    @bookings = bookings
  end

  def hosts_count
    @users.host.count
  end

  def cleaners_count
    @users.cleaner.count
  end

  def properties_count
    @properties.count
  end

  def bookings_count
    @bookings.count
  end

  # Todos os status aparecem, inclusive os que estão com zero.
  def bookings_by_status
    counts = @bookings.group(:status).count
    Booking.statuses.keys.index_with { |status| counts.fetch(status, 0) }
  end
end
