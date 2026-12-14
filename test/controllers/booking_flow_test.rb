require "test_helper"
require_relative "../support/booking_test_helpers"

class BookingFlowTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "host@example.test")
    @cleaner = create_user(:cleaner, "cleaner@example.test", price_per_cleaning: 150)
    @property = Property.create!(
      user: @host,
      name: "Sunset Loft",
      address: "100 Main Street",
      neighborhood: "Downtown",
      bedrooms: 2,
      bathrooms: 1,
      notes: "Fresh linens are in the closet.",
      access_instructions: "Keypad code: 1234"
    )
    @starts_at = Time.zone.local(2030, 1, 7, 10)
    @ends_at = @starts_at + 2.hours
    Availability.create!(
      user: @cleaner,
      wday: @starts_at.wday,
      starts_at: Time.zone.parse("08:00"),
      ends_at: Time.zone.parse("18:00")
    )
  end

  test "host requests, cleaner accepts and completes, and private access unlocks after acceptance" do
    booking = create_booking_from_host
    assert_private_until_accepted(booking)
    accept_booking(booking)
    complete_booking_as_cleaner(booking)
  end

  test "a direct booking request rejects an available cleaner with an incomplete profile" do
    sign_in @host
    @cleaner.update!(price_per_cleaning: 0)
    assert_no_difference(["Booking.count", "Task.count"]) do
      post host_property_bookings_path(@property), params: booking_request_params
    end
    assert_response :unprocessable_entity
    assert_includes response.body, "must have a complete professional profile"
  end

  test "when the cleaner accepts one request, the other pending request for that time is declined" do
    accepted = request_booking(host: @host, cleaner: @cleaner, property: @property,
                               starts_at: @starts_at, ends_at: @ends_at)
    competing = request_booking(host: @host, cleaner: @cleaner, property: create_property(@host, name: "Beach House"),
                                starts_at: @starts_at, ends_at: @ends_at)
    sign_in @cleaner

    patch accept_cleaner_booking_path(accepted)

    assert_redirected_to cleaner_booking_path(accepted)
    assert_equal "Booking accepted.", flash[:notice]
    assert accepted.reload.accepted?
    assert competing.reload.declined?

    patch accept_cleaner_booking_path(competing)
    assert_equal "You are not authorized to perform this action.", flash[:alert]
    assert competing.reload.declined?
    get cleaner_bookings_path
    assert_response :success
  end

  test "cleaner cannot start a cleaning before its scheduled day" do
    booking = request_booking(host: @host, cleaner: @cleaner, property: @property,
                              starts_at: @starts_at, ends_at: @ends_at).accept!
    sign_in @cleaner

    patch start_cleaner_booking_path(booking)

    assert_redirected_to cleaner_booking_path(booking)
    assert_match "cannot be started before that day", flash[:alert]
    assert booking.reload.accepted?
  end

  test "host cannot request a cleaning for a time that has already passed" do
    travel_to(@starts_at + 1.minute) do
      sign_in @host

      assert_no_difference "Booking.count" do
        post host_property_bookings_path(@property), params: booking_request_params
      end

      assert_response :unprocessable_entity
      assert_includes response.body, "Starts at can&#39;t be in the past"
    end
  end

  test "a request nobody answered leaves the cleaner's queue once its time has passed" do
    booking = request_booking(host: @host, cleaner: @cleaner, property: @property,
                              starts_at: @starts_at, ends_at: @ends_at)
    sign_in @cleaner

    travel_to(@starts_at - 1.minute) do
      get cleaner_bookings_path
      assert booking.reload.pending?
    end

    travel_to(@starts_at + 1.minute) do
      get cleaner_bookings_path
      assert_response :success
      assert booking.reload.declined?

      patch accept_cleaner_booking_path(booking)
      assert_redirected_to root_path
      assert booking.reload.declined?
    end
  end

  test "signing in and public pages work with nothing to close and without a session" do
    get root_path
    assert_response :success

    sign_in @host
    get host_bookings_path
    assert_response :success
  end

  test "admin can filter and inspect bookings but cannot change their status" do
    booking = Booking.request!(
      host: @host,
      cleaner: @cleaner,
      property: @property,
      attributes: { starts_at: @starts_at, ends_at: @ends_at }
    )
    admin = create_user(:admin, "admin@example.test")
    sign_in admin

    get admin_bookings_path(status: "pending")
    assert_response :success
    assert_includes response.body, "Sunset Loft"
    get admin_booking_path(booking)
    assert_response :success
    assert_no_match(/Accept|Decline|Start cleaning|Complete cleaning/, response.body)
    patch "/admin/bookings/#{booking.id}/accept"
    assert_response :not_found
  end

  test "users cannot access bookings outside their role and assignment" do
    booking = Booking.request!(
      host: @host,
      cleaner: @cleaner,
      property: @property,
      attributes: { starts_at: @starts_at, ends_at: @ends_at }
    )
    another_cleaner = create_user(:cleaner, "other@example.test")

    sign_in another_cleaner
    get cleaner_booking_path(booking)
    assert_response :not_found

    sign_out another_cleaner
    another_host = create_user(:host, "other-host@example.test")
    sign_in another_host
    get host_booking_path(booking)
    assert_response :not_found

    sign_out another_host
    sign_in @host
    get admin_bookings_path
    assert_redirected_to root_path
  end

  test "public registration cannot create an admin account" do
    post user_registration_path, params: {
      user: {
        email: "public-admin@example.test",
        password: "password",
        password_confirmation: "password",
        name: "Public User",
        role: "admin"
      }
    }

    assert_no_difference("User.count") do
      post user_registration_path, params: { user: { email: "public-admin@example.test", password: "password",
                                                      password_confirmation: "password", name: "Public User",
                                                      role: "admin" } }
    end
  end
end
