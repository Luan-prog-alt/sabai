require "test_helper"
require_relative "../support/job_board_test_helpers"

# A vaga só vai ao mural depois do checkout simulado, começa depois do checkout do hóspede,
# e o cleaner vê o checklist e as fotos do imóvel antes de se candidatar, mas não o endereço.
class JobCheckoutTest < ActionDispatch::IntegrationTest
  include JobBoardTestHelpers

  setup { setup_job_board }

  test "a new job waits for payment, stays off the board, and goes live once the host confirms" do
    sign_in @host
    post host_job_posts_path, params: { job_post: job_params }
    job = JobPost.sole
    assert_redirected_to checkout_host_job_post_path(job)
    follow_redirect!
    assert_select "#checkout-summary", text: /Sunset Loft.*11:00 AM.*4 items.*\$100\.00/m
    assert_select "#checkout-payment", text: /nothing is charged/

    sign_out @host
    sign_in @cleaner
    get cleaner_jobs_path
    assert_select "a[href='#{cleaner_job_path(job)}']", 0
    get cleaner_job_path(job)
    assert_response :not_found
    patch pay_host_job_post_path(job)
    assert_redirected_to root_path
    assert job.reload.awaiting_payment?
    sign_out @cleaner

    sign_in @host
    get host_job_post_path(job)
    assert_select "#job-awaiting-payment a[href='#{checkout_host_job_post_path(job)}']"
    patch pay_host_job_post_path(job)
    assert_redirected_to host_job_post_path(job)
    assert job.reload.open?
    assert_not_nil job.paid_at
    patch pay_host_job_post_path(job)
    assert_redirected_to root_path
    get checkout_host_job_post_path(job)
    assert_redirected_to root_path
    sign_out @host

    sign_in @cleaner
    get cleaner_job_path(job)
    assert_response :success
  end

  test "an unpaid job cannot receive applications or be hired, and the host can cancel it" do
    job = create_job_post(status: :awaiting_payment)
    assert_raises(ActiveRecord::RecordInvalid, JobPost::NotOpen) { apply_to(job, @cleaner, 100) }
    job.cancel!
    assert job.cancelled?
    assert_raises(JobPost::NotOpen) { job.pay! }
  end

  test "a job cannot start before the guest checkout of the property" do
    @property.update!(check_out_minute: 12 * 60)
    sign_in @host
    assert_no_difference "JobPost.count" do
      post host_job_posts_path, params: { job_post: job_params }
    end
    assert_response :unprocessable_entity
    assert_includes response.body, "must be at or after the guest checkout (12:00 PM)"
  end

  test "the cleaner sees the checklist and photos before applying, never the name or address" do
    @property.update!(cleaning_checklist: "Change the linen\n  \nWash the balcony\nChange the linen")
    File.open(Rails.root.join("app/assets/images/sabai-cleaning.webp")) do |image|
      @property.photo.attach(io: image, filename: "room.webp", content_type: "image/webp")
    end
    job = create_job_post

    sign_in @cleaner
    get cleaner_job_path(job)
    assert_select "#job-checklist li", 2
    assert_select "#job-checklist li", text: "Wash the balcony"
    assert_select "#property-photos img[alt='Property photo 1']"
    assert_select "#job-details", text: /Guest checkout\s*11:00 AM/
    assert_no_match(/Sunset Loft|100 Main Street|Keypad/, response.body)

    apply_to(job, @cleaner, 100)
    booking = job.hire!(job.job_applications.sole)
    assert_equal ["Change the linen", "Wash the balcony"], booking.tasks.order(:id).pluck(:description)
  end

  test "a direct request shows the property checklist and photos to the cleaner before accepting, not the address" do
    @property.update!(cleaning_checklist: "Water the plants")
    File.open(Rails.root.join("app/assets/images/sabai-cleaning.webp")) do |image|
      @property.photo.attach(io: image, filename: "room.webp", content_type: "image/webp")
    end
    booking = Booking.request!(host: @host, cleaner: @cleaner, property: @property,
                               attributes: { starts_at: @starts_at, ends_at: @starts_at + 2.hours })

    sign_in @cleaner
    get cleaner_booking_path(booking)
    assert booking.pending?
    assert_select ".sabai-booking-checklist li", text: /Water the plants/
    assert_select "#property-photos img[alt='Property photo 1']"
    assert_no_match(/100 Main Street|Keypad/, response.body)
  end

  test "without a checklist the standard tasks apply, and the checklist has limits" do
    assert_equal Booking::DEFAULT_TASKS, @property.checklist
    @property.cleaning_checklist = (1..21).map { |n| "Task #{n}" }.join("\n")
    assert_not @property.valid?
    @property.cleaning_checklist = "x" * 121
    assert_not @property.valid?

    sign_in @host
    patch host_property_path(@property), params: { property: { cleaning_checklist: "Water the plants" } }
    assert_equal ["Water the plants"], @property.reload.checklist
  end

  private

  def job_params
    { property_id: @property.id, starts_at: @starts_at.iso8601, ends_at: (@starts_at + 2.hours).iso8601,
      suggested_price: 100 }
  end
end
