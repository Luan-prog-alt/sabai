require "test_helper"
require_relative "../../support/booking_test_helpers"

class CleanerConfirmationsTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "confirmation-host@example.test")
    @cleaner = create_user(:cleaner, "confirmation-cleaner@example.test", name: "Carla Test", price_per_cleaning: 145)
    @property = create_property(@host, name: "The Garden Studio", notes: "Fresh linen is in the closet.",
                               access_instructions: "Use the back gate.")
    @start = Time.zone.local(2030, 1, 8, 10)
    create_availability(@cleaner, @start.wday)
  end

  test "shows the confirmed booking, highlights it in chronological order and exposes only its access details" do
    booking = book(@start).accept!
    earlier_property = create_property(@host, name: "Early Loft", address: "12 Private Street",
                                       access_instructions: "Earlier job access code")
    earlier = book(@start - 2.hours, property: earlier_property).accept!
    later = book(@start + 2.hours).accept!
    book(@start + 4.hours)
    sign_in @cleaner

    get confirmation_cleaner_booking_path(booking)

    assert_response :success
    assert_includes response.headers["Cache-Control"], "no-store"
    assert_select "meta[name=turbo-cache-control][content=no-cache]"
    assert_select "h1", text: "You’re booked, Carla!"
    assert_select "#confirmed-property-heading", text: @property.name
    assert_select ".cleaner-confirmation-facts", text: /10:00 AM.*11:00 AM.*1 hr.*\$145\.00/m
    assert_equal [earlier.id, booking.id, later.id], timeline_ids
    assert_select ".cleaner-confirmation-timeline .is-selected[data-booking-id=?]", booking.id
    assert_includes response.body, @property.address
    assert_includes response.body, @property.access_instructions
    assert_includes response.body, @property.notes
    assert_includes response.body, booking.note
    assert_not_includes response.body, earlier_property.address
    assert_not_includes response.body, earlier_property.access_instructions
    assert_select "input[type=checkbox]", count: 0
    assert_select "a[href=?]", cleaner_schedule_path(date: @start.to_date), text: "View my schedule"
    assert_select "a[href=?]", cleaner_jobs_path, text: "Find another job"
  end

  test "shows an attached property photo and handles the empty preparation state" do
    @property.update!(notes: nil)
    File.open(Rails.root.join("app/assets/images/sabai-cleaning.webp")) do |photo|
      @property.photo.attach(io: photo, filename: "studio.webp", content_type: "image/webp")
    end
    booking = book(@start, note: nil).accept!
    sign_in @cleaner

    get confirmation_cleaner_booking_path(booking)

    assert_response :success
    assert_select ".cleaner-confirmation-summary img[src$='/studio.webp']"
    assert_select ".cleaner-confirmation-support", text: /No preparation notes were provided/
  end

  test "the job checklist opened from the confirmation links back to that confirmation" do
    booking = book(@start).accept!
    sign_in @cleaner

    get cleaner_schedule_path(date: @start.to_date)
    get css_select(".cleaner-confirmation-link").first["href"]
    assert_response :success

    get css_select("section[aria-labelledby='preparation-heading'] a").first["href"]
    assert_response :success
    assert_select ".sabai-booking-footer a[href=?]", confirmation_cleaner_booking_path(booking),
                  text: "Back to Confirmation"
    assert_select ".sabai-booking-footer a[href=?]", cleaner_requests_path, count: 0
  end

  test "requires authentication and rejects a host, admin or another cleaner" do
    booking = book(@start).accept!
    path = confirmation_cleaner_booking_path(booking)
    get path
    assert_redirected_to new_user_session_path

    admin = create_user(:admin, "confirmation-admin@example.test")
    [@host, admin].each do |user|
      sign_in user
      get path
      assert_redirected_to root_path
      sign_out user
    end

    sign_in create_user(:cleaner, "confirmation-other@example.test")
    get path
    assert_response :not_found
    assert_not_includes response.body, @property.access_instructions
  end

  test "blocks pending cancelled and declined bookings" do
    pending = book(@start)
    cancelled = book(@start + 1.hour)
    cancelled.cancel!
    declined = book(@start + 2.hours)
    declined.decline!
    sign_in @cleaner
    get cleaner_schedule_path
    assert_response :success

    [pending, cancelled, declined].each do |booking|
      get confirmation_cleaner_booking_path(booking)
      assert_response :not_found
      assert_not_includes response.body, @property.access_instructions
    end
  end

  private

  def book(starts_at, property: @property, note: "Please leave the spare keys inside.")
    Booking.request!(host: @host, cleaner: @cleaner, property: property,
                     attributes: { starts_at: starts_at, ends_at: starts_at + 1.hour, note: note })
  end

  def timeline_ids
    css_select(".cleaner-confirmation-timeline [data-booking-id]").map { |node| node["data-booking-id"].to_i }
  end
end
