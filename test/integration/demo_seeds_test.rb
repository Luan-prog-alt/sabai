require "test_helper"
require_relative "../support/area_test_helpers"

class DemoSeedsTest < ActiveSupport::TestCase
  include AreaTestHelpers

  setup do
    @previous_password = ENV.fetch("SABAI_DEMO_PASSWORD", nil)
    @previous_demo_reviews = ENV.delete("SABAI_DEMO_REVIEWS")
    ENV["SABAI_DEMO_PASSWORD"] = SecureRandom.alphanumeric(20)
  end

  teardown do
    ENV["SABAI_DEMO_PASSWORD"] = @previous_password
    ENV["SABAI_DEMO_REVIEWS"] = @previous_demo_reviews
  end

  test "the seeds tell the demo story with Alex, Maria and the Sunset Loft" do
    load_seeds

    alex = User.find_by!(email: "alex.host@sabai.test")
    maria = User.find_by!(email: "maria.cleaner@sabai.test")
    sunset_loft = Property.find_by!(name: "Sunset Loft")

    assert alex.host?
    assert maria.cleaner?
    assert_equal 95, maria.price_per_cleaning
    assert_equal 7, maria.availabilities.count
    assert_equal alex, sunset_loft.user
    assert sunset_loft.notes.present?
    assert sunset_loft.access_instructions.present?
  end

  test "Alex and Maria already have one completed and reviewed cleaning" do
    load_seeds

    booking = Property.find_by!(name: "Sunset Loft").bookings.completed.sole

    assert booking.completed?
    assert_equal "maria.cleaner@sabai.test", booking.cleaner.email
    assert booking.tasks.all?(&:done?)
    assert_equal 5, booking.review.rating
  end

  test "past sample cleanings are dated on the day of the cleaning, not the day the seeds ran" do
    load_seeds

    past = Booking.completed.where("starts_at < created_at")
    assert_operator past.count, :>=, 2
    past.each do |booking|
      assert_equal booking.starts_at, booking.started_at
      assert_equal booking.ends_at, booking.completed_at
    end

    maria = User.find_by!(email: "maria.cleaner@sabai.test")
    this_week = maria.cleaner_bookings.completed.where(completed_at: Time.current.all_week)
    assert_empty this_week, "last week's cleaning must not count as this week's earnings"
  end

  test "optional demo reviews give three more cleaners ratings without duplicating bookings" do
    load_seeds
    counts = record_counts
    ENV["SABAI_DEMO_REVIEWS"] = "1"
    load_seeds

    assert_equal counts.fetch("Booking") + 3, Booking.count
    assert_equal counts.fetch("Review") + 3, Review.count
    { carla: 5, diego: 4, elisa: 5 }.each do |name, rating|
      cleaner = User.find_by!(email: "#{name}.cleaner@sabai.test")
      review = cleaner.reviews.sole

      assert_equal rating, review.rating
      assert review.booking.completed_manual?
      assert review.booking.tasks.all?(&:done?)
    end

    review = User.find_by!(email: "carla.cleaner@sabai.test").reviews.sole
    review.update!(comment: "Updated for the live demo.")
    counts = record_counts
    load_seeds

    assert_equal counts, record_counts
    assert_equal "Updated for the live demo.", review.reload.comment
  end

  test "Maria stays free for a request made live at the demo" do
    load_seeds
    maria = User.find_by!(email: "maria.cleaner@sabai.test")

    (1..7).each do |days|
      starts_at = (Time.zone.today + days.days).in_time_zone + 11.hours

      assert_includes User.available_for(starts_at, starts_at + 2.hours), maria, "busy on #{starts_at.to_date}"
    end
  end

  test "the sample bookings cover every status, one of each" do
    load_seeds
    samples = Booking.joins(:property).where(properties: { name: ["Copacabana Studio", "Ipanema Two Bedroom", "Botafogo Loft"] })
                     .where.not(cleaner: nearby_cleaners)

    assert_equal Booking.statuses.keys.sort.index_with { 1 }, samples.group(:status).count
  end

  test "every sample cleaner and property has an area point, so distances show in the demo" do
    load_seeds
    maria = User.find_by!(email: "maria.cleaner@sabai.test")
    carla = User.find_by!(email: "carla.cleaner@sabai.test")
    sunset_loft = Property.find_by!(name: "Sunset Loft")

    assert_empty User.cleaners.reject(&:area_point).map(&:email)
    assert_empty Property.all.reject(&:area_point).map(&:name)
    assert_equal 0, sunset_loft.distance_km_to(maria)
    assert_equal 4, sunset_loft.distance_km_to(carla)
  end

  test "records seeded before the distance existed get their area point on the next run" do
    load_seeds
    User.cleaners.update_all(area_latitude: nil, area_longitude: nil)
    Property.update_all(area_latitude: nil, area_longitude: nil)

    load_seeds

    assert_empty User.cleaners.reject(&:area_point).map(&:email)
    assert_empty Property.all.reject(&:area_point).map(&:name)
  end

  test "the job board starts with one open job at the Sunset Loft that Maria can find" do
    load_seeds
    maria = User.find_by!(email: "maria.cleaner@sabai.test")

    job_post = JobPost.open.upcoming.joins(:property).where(properties: { name: "Sunset Loft" }).sole

    assert job_post.fits?(maria)
    assert_equal 1, job_post.job_applications.pending.where.not(cleaner: nearby_cleaners).count
    assert_not job_post.job_applications.exists?(cleaner: maria)
  end

  test "running the seeds twice creates nothing new" do
    load_seeds
    counts = record_counts

    load_seeds

    assert_equal counts, record_counts
  end

  test "sample accounts only use the reserved test domain" do
    load_seeds

    emails = User.where.not(role: :admin).pluck(:email)

    assert emails.any?
    assert emails.all? { |email| email.end_with?("@sabai.test") }, "found a sample account outside @sabai.test"
  end

  test "without the demo password no sample data is created" do
    ENV["SABAI_DEMO_PASSWORD"] = nil

    load_seeds

    assert_equal 0, User.where.not(role: :admin).count
    assert_equal 0, Property.count
    assert_equal 0, Booking.count
  end

  test "every property has five cleaners nearby, with a point of their own for the map" do
    load_seeds

    demo_properties.find_each do |property|
      nearby = nearby_cleaners.where("email LIKE ?", "nearby-#{property.id}-%").to_a

      assert_equal 5, nearby.size, property.name
      assert_equal 5, nearby.map(&:area_point).uniq.size, "pins of #{property.name} overlap"
      nearby.each do |cleaner|
        assert_operator property.distance_km_to(cleaner), :<=, 1
        assert_equal 7, cleaner.availabilities.count
      end
    end
  end

  test "properties in the same neighborhood do not stack their nearby cleaners on the same pins" do
    load_seeds
    ana = User.find_by!(email: "ana.host@sabai.test")
    twin = ana.properties.create!(name: "Second Copacabana", address: "Rua Exemplo, 200", neighborhood: "Copacabana",
                                  bedrooms: 1, bathrooms: 1)

    load_seeds

    points = nearby_cleaners.map(&:area_point)
    assert_equal 5, nearby_cleaners.where("email LIKE ?", "nearby-#{twin.id}-%").count
    assert_equal points.size, points.uniq.size
  end

  test "a property registered by hand gets nearby cleaners nobody can sign in as with the demo password" do
    host = User.create!(role: :host, email: "real.host@example.test", password: SecureRandom.alphanumeric(20), name: "Real Host")
    property = host.properties.create!(name: "Real flat", address: "Rua Real, 1", neighborhood: "Botafogo", bedrooms: 1, bathrooms: 1)

    load_seeds

    nearby = User.cleaners.where("email LIKE ?", "nearby-#{property.id}-%")
    assert_equal 5, nearby.count
    assert_equal 2, property.bookings.pending.count
    assert nearby.none? { |cleaner| cleaner.valid_password?(ENV.fetch("SABAI_DEMO_PASSWORD")) }
    assert User.find_by!(email: "carla.cleaner@sabai.test").valid_password?(ENV.fetch("SABAI_DEMO_PASSWORD"))
  end

  test "in production the seeds leave the properties of real hosts untouched" do
    host = User.create!(role: :host, email: "real.host@example.test", password: SecureRandom.alphanumeric(20), name: "Real Host")
    property = host.properties.create!(name: "Real flat", address: "Rua Real, 1", neighborhood: "Botafogo", bedrooms: 1, bathrooms: 1)
    previous = ENV.fetch("SABAI_SEED_REAL_PROPERTIES", nil)
    ENV["SABAI_SEED_REAL_PROPERTIES"] = "false"

    load_seeds

    assert_empty User.where("email LIKE ?", "nearby-#{property.id}-%")
    assert_empty property.bookings
    assert_empty JobPost.where(property: property)
    sunset_loft = Property.find_by!(name: "Sunset Loft")
    assert_equal 5, User.where("email LIKE ?", "nearby-#{sunset_loft.id}-%").count
  ensure
    ENV["SABAI_SEED_REAL_PROPERTIES"] = previous
  end

  test "a property without a city in a neighborhood the seeds do not know is skipped without asking the map" do
    host = User.create!(role: :host, email: "far.host@example.test", password: SecureRandom.alphanumeric(20), name: "Far Host")
    property = host.properties.create!(name: "Far flat", address: "Rua Longe, 1", neighborhood: "Bairro Desconhecido",
                                       bedrooms: 1, bathrooms: 1)

    load_seeds

    assert_empty User.where("email LIKE ?", "nearby-#{property.id}-%")
    assert User.exists?(email: "maria.cleaner@sabai.test")
  end

  test "a property whose neighborhood the map does not know gets its nearby cleaners around the city center" do
    property = hand_registered_property(neighborhood: "Enseada", city: "Guarujá", state: "SP", country_code: "BR")
    city_center = { coordinates: [-46.2564, -23.9931], precision: "approximate_city" }

    load_seeds(lookup: ->(_property, exact:) { city_center unless exact })

    nearby = User.cleaners.where("email LIKE ?", "nearby-#{property.id}-%")
    assert_equal 5, nearby.count
    assert_equal 2, property.bookings.pending.count
    # Centro arredondado a duas casas (-23.99, -46.26) mais o deslocamento de cada posição.
    assert_equal [[-23.986, -46.259], [-23.993, -46.256], [-23.989, -46.265], [-23.995, -46.262], [-23.987, -46.255]],
                 nearby.order(:email).map(&:area_point)
    assert_equal [nil, nil, nil], property.reload.values_at(:area_latitude, :area_longitude, :area_coordinate_source)
  end

  test "a property in Rio outside the seed neighborhoods is looked up on the map instead of skipped" do
    property = hand_registered_property(neighborhood: "Tijuca", city: "Rio de Janeiro", state: "RJ", country_code: "BR")
    looked_up = []
    lookup = lambda do |record, exact:|
      looked_up << [record.name, exact]
      { coordinates: [-43.2331, -22.9254], precision: "approximate_neighborhood" }
    end

    load_seeds(lookup: lookup)

    assert_equal [["Hand flat", false]], looked_up
    assert_equal 5, User.cleaners.where("email LIKE ?", "nearby-#{property.id}-%").count
  end

  test "a property the map cannot locate is skipped without stopping the seeds" do
    property = hand_registered_property(neighborhood: "Enseada", city: "Guarujá", state: "SP", country_code: "BR")

    load_seeds(lookup: ->(_property, exact:) {})

    assert_empty User.where("email LIKE ?", "nearby-#{property.id}-%")
    assert User.exists?(email: "maria.cleaner@sabai.test")
  end

  test "the map population is fictional, takes no requests and shows up only as counts on the public map" do
    2.times { load_seeds }

    assert_equal [100, 200], [map_hosts.where(role: :host).count, map_cleaners.cleaners.count]
    assert_equal 100, Property.where(user: map_hosts).count
    (Property.where(user: map_hosts).to_a + map_cleaners.to_a).each { |record| assert record.area_point, record.name }
    assert_equal 200, map_cleaners.with_complete_cleaner_profile.count
    assert_empty map_cleaners.active
    assert((map_hosts.to_a + map_cleaners.to_a).none? { |user| user.valid_password?(ENV.fetch("SABAI_DEMO_PASSWORD")) })
    centers = { "Copacabana" => [-22.972, -43.185], "Meier" => [-22.902, -43.279] }
    (Property.where(user: map_hosts).to_a + map_cleaners.to_a).each do |record|
      center = centers[record.area_name] or next

      assert_operator Area.distance_km(center, record.area_point), :<=, 1.2, record.name
    end
    assert_empty Availability.where(user: map_cleaners)
    assert_empty Booking.where(property: Property.where(user: map_hosts))
    assert_empty JobPost.where(property: Property.where(user: map_hosts))
    assert_empty nearby_cleaners.where("email LIKE ANY (ARRAY[?])",
                                       Property.where(user: map_hosts).ids.map { |id| "nearby-#{id}-%" })
    assert(Property.where(user: map_hosts).all? { |property| property.address.start_with?("Rua Exemplo") })

    overview = MapPins.public_overview
    assert_equal [%i[coordinates count kind]], overview[:pins].map { |pin| pin.keys.sort }.uniq
    assert_operator overview[:pins].count { |pin| pin[:kind] == "host" }, :>=, 40
    assert_operator overview[:pins].count { |pin| pin[:kind] == "cleaner" }, :>=, 60
    assert_no_match(/@|Rua Exemplo|Stay/, overview.to_json)
  end

  test "the public map shows nothing of a hand registered property or of the demo cleaners around it" do
    property = hand_registered_property(neighborhood: "Enseada", city: "Guarujá", state: "SP", country_code: "BR")
    city_center = { coordinates: [-46.2564, -23.9931], precision: "approximate_city" }
    load_seeds(lookup: ->(_property, exact:) { city_center unless exact })

    assert_equal 5, User.where("email LIKE ?", "nearby-#{property.id}-%").count
    assert_empty(MapPins.public_overview[:pins].select { |pin| pin[:coordinates].last < -23.5 })
  end

  test "the nearby cleaners applied to the open job of their property and two have a pending request" do
    load_seeds

    demo_properties.find_each do |property|
      nearby = nearby_cleaners.where("email LIKE ?", "nearby-#{property.id}-%")
      job_post = JobPost.open.upcoming.where(property: property).sole

      assert_equal 5, job_post.job_applications.pending.where(cleaner: nearby).count, property.name
      assert_equal 2, property.bookings.pending.where(cleaner: nearby).count, property.name
    end
  end

  test "pending requests to nearby cleaners never collide with the request made live at the demo" do
    load_seeds
    week = Time.zone.today.in_time_zone..(Time.zone.today + 8.days).in_time_zone

    assert_empty Booking.pending.where(cleaner: nearby_cleaners, starts_at: week)
  end

  private

  # Os imóveis da demo, sem os que só povoam o mapa.
  def demo_properties
    Property.where.not(user: map_hosts)
  end

  def map_hosts
    User.where("email LIKE ?", "map-host-%@sabai.test")
  end

  def map_cleaners
    User.where("email LIKE ?", "map-cleaner-%@sabai.test")
  end

  def nearby_cleaners
    User.cleaners.where("email LIKE ?", "nearby-%@sabai.test")
  end

  # Os seeds nunca chegam ao mapa de verdade: sem um lookup combinado, qualquer consulta derruba o teste.
  NO_LOOKUP = ->(property, exact:) { raise "unexpected map lookup for #{property.name} (exact: #{exact})" }

  def load_seeds(lookup: NO_LOOKUP)
    with_map_lookup(lookup) { capture_io { Rails.application.load_seed } }
  end

  def hand_registered_property(**area)
    host = User.create!(role: :host, email: "hand.host@example.test", password: SecureRandom.alphanumeric(20), name: "Hand Host")
    host.properties.create!(name: "Hand flat", address: "Rua Exemplo, 1", street: "Rua Exemplo", street_number: "1",
                            postal_code: "11440000", bedrooms: 1, bathrooms: 1, **area)
  end

  def record_counts
    [User, Availability, Property, Booking, Task, Review, JobPost, JobApplication, BookingMessage, SupportTicket,
     SupportTicketMessage].to_h { |model| [model.name, model.count] }
  end
end
