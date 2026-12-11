require "test_helper"

class DemoSeedsTest < ActiveSupport::TestCase
  setup do
    @previous_password = ENV.fetch("SABAI_DEMO_PASSWORD", nil)
    ENV["SABAI_DEMO_PASSWORD"] = SecureRandom.alphanumeric(20)
  end

  teardown do
    ENV["SABAI_DEMO_PASSWORD"] = @previous_password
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

    booking = Property.find_by!(name: "Sunset Loft").bookings.sole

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

    job_post = JobPost.open.upcoming.sole

    assert_equal "Sunset Loft", job_post.property.name
    assert job_post.fits?(maria)
    assert_equal 1, job_post.job_applications.pending.count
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

  private

  def load_seeds
    capture_io { Rails.application.load_seed }
  end

  def record_counts
    [User, Availability, Property, Booking, Task, Review, JobPost, JobApplication, BookingMessage, SupportTicket,
     SupportTicketMessage].to_h { |model| [model.name, model.count] }
  end
end
