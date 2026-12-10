require_relative "booking_test_helpers"

module RatingTestHelpers
  include BookingTestHelpers

  def create_rated_cleaner(name, ratings: [])
    cleaner = create_user(:cleaner, "#{name.downcase}@example.test", name: name, price_per_cleaning: 100)
    (0..6).each { |wday| create_availability(cleaner, wday) }
    ratings.each { |rating| review_a_cleaning(cleaner, rating) }
    cleaner
  end

  # Uma limpeza concluída em um dia próprio, avaliada pelo host com a nota dada.
  def review_a_cleaning(cleaner, rating)
    @rating_host ||= create_user(:host, "rating-host@example.test")
    @rating_property ||= create_property(@rating_host)
    @cleaning_day = (@cleaning_day || 2.days.from_now.change(hour: 9)) + 1.day
    booking = request_booking(host: @rating_host, cleaner: cleaner, property: @rating_property,
                              starts_at: @cleaning_day, ends_at: @cleaning_day + 2.hours)
    Review.create!(booking: finish_cleaning(booking), rating: rating)
  end

  def finish_cleaning(booking)
    booking.accept!
    travel_to(booking.starts_at) do
      booking.start!
      booking.tasks.find_each { |task| task.update!(done: true) }
      booking.complete!
    end
    booking
  end
end
