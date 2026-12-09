require "test_helper"
require_relative "../support/booking_test_helpers"

class AdminBookingsTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  STATUS_ACTIONS = %w[accept decline start complete cancel].freeze

  setup do
    @host = create_user(:host, "host@example.test", name: "Helena Host")
    @cleaner = create_user(:cleaner, "cleaner@example.test", name: "Caio Cleaner", price_per_cleaning: 125)
    @property = create_property(@host, name: "Sunset Loft")
    @starts_at = Time.zone.local(2030, 1, 7, 10)
    create_availability(@cleaner, @starts_at.wday)
    @pending = request_booking(host: @host, cleaner: @cleaner, property: @property,
                               starts_at: @starts_at, ends_at: @starts_at + 2.hours)
    @accepted = request_booking(host: @host, cleaner: @cleaner, property: @property,
                                starts_at: @starts_at + 1.week, ends_at: @starts_at + 1.week + 2.hours)
    @accepted.accept!
    @admin = create_user(:admin, "admin@example.test")
  end

  test "the list shows every booking with host, cleaner and status" do
    sign_in @admin
    get admin_bookings_path

    assert_response :success
    assert_select "tbody tr", count: 2
    assert_select "#bookings-count", text: "2 bookings"
    assert_select "tbody tr:first-child td", text: /Helena Host/
    assert_select "tbody tr:first-child td", text: /Caio Cleaner/
    assert_select "a[href=?]", admin_booking_path(@pending)
    assert_select "a[href=?]", admin_booking_path(@accepted)
  end

  test "the status filter keeps only the matching bookings" do
    sign_in @admin
    get admin_bookings_path(status: "accepted")

    assert_response :success
    assert_select "tbody tr", count: 1
    assert_select "a[href=?]", admin_booking_path(@accepted)
    assert_select "a[href=?]", admin_booking_path(@pending), count: 0
    assert_select "select[name=status] option[selected]", text: "Accepted"
  end

  test "a filter with no bookings says so" do
    sign_in @admin
    get admin_bookings_path(status: "completed")

    assert_response :success
    assert_select "tbody tr", count: 0
    assert_select ".sabai-empty", text: "No bookings match this filter."
  end

  test "an unknown status goes back to the full list" do
    sign_in @admin
    get admin_bookings_path(status: "paid")

    assert_redirected_to admin_bookings_path
    follow_redirect!
    assert_select ".alert", text: /Unknown booking status/
  end

  test "the detail shows host, cleaner, dates and checklist" do
    sign_in @admin
    get admin_booking_path(@pending)

    assert_response :success
    assert_select "h1", text: "Sunset Loft"
    assert_select "#booking-people", text: /Helena Host.*host@example\.test/m
    assert_select "#booking-people", text: /Caio Cleaner.*cleaner@example\.test/m
    assert_select "#booking-dates dd", text: I18n.l(@pending.starts_at, format: :long)
    assert_select "#booking-dates dd", text: I18n.l(@pending.ends_at, format: :long)
    assert_select "#booking-checklist li", count: Booking::DEFAULT_TASKS.size
    assert_select "#checklist-progress", text: "0 of 4 done"
  end

  test "the detail offers nothing that changes the booking" do
    sign_in @admin
    get admin_booking_path(@pending)

    assert_select "main form", count: 0
    assert_select "main button", count: 0
    assert_select "main input", count: 0
  end

  test "the admin has no route to change a booking status" do
    sign_in @admin

    STATUS_ACTIONS.each do |action|
      patch "/admin/bookings/#{@pending.id}/#{action}"
      assert_response :not_found
    end
    patch "/admin/bookings/#{@pending.id}", params: { booking: { status: "accepted" } }
    assert_response :not_found
    assert @pending.reload.pending?
  end

  test "the booking policy lets the admin read and nothing else" do
    policy = BookingPolicy.new(@admin, @pending)

    assert policy.index?
    assert policy.show?
    (STATUS_ACTIONS + %w[create complete_task]).each do |action|
      assert_not policy.public_send("#{action}?"), "admin should not be allowed to #{action}"
    end
  end

  test "host and cleaner cannot open the admin detail" do
    [@host, @cleaner].each do |user|
      sign_in user
      get admin_booking_path(@pending)
      assert_redirected_to root_path
      sign_out :user
    end
  end
end
