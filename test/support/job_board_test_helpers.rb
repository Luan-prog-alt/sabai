require_relative "booking_test_helpers"

module JobBoardTestHelpers
  include BookingTestHelpers

  def setup_job_board
    @host = create_user(:host, "host@example.test", name: "Helena Host")
    @cleaner = create_user(:cleaner, "cleaner@example.test", name: "Caio Cleaner", price_per_cleaning: 95)
    @rival = create_user(:cleaner, "rival@example.test", name: "Rita Rival", price_per_cleaning: 120)
    @property = create_property(@host, name: "Sunset Loft", address: "100 Main Street",
                                       access_instructions: "Keypad code: 1234")
    @starts_at = 3.days.from_now.change(hour: 11, min: 0)
    [@cleaner, @rival].each { |cleaner| create_availability(cleaner, @starts_at.wday) }
  end

  def create_job_post(**attributes)
    JobPost.create!(
      { property: @property, starts_at: @starts_at, ends_at: @starts_at + 2.hours, suggested_price: 100 }.merge(attributes)
    )
  end

  def apply_to(job_post, cleaner, price)
    JobApplication.submit!(job_post: job_post, cleaner: cleaner, proposed_price: price)
  end
end
