require "test_helper"
require_relative "../support/booking_test_helpers"

class BookingLifecycleFlowTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "lifecycle-host@example.test")
    @cleaner = create_user(:cleaner, "lifecycle-cleaner@example.test", name: "Morgan Lee", price_per_cleaning: 150)
    property = create_property(@host, name: "Hilltop Loft")
    @starts_at = Time.zone.local(2030, 1, 7, 10)
    create_availability(@cleaner, @starts_at.wday)
    @booking = request_booking(host: @host, cleaner: @cleaner, property: property,
                               starts_at: @starts_at, ends_at: @starts_at + 2.hours).accept!
  end

  test "start is disabled before the scheduled day and becomes available on the scheduled day" do
    sign_in @cleaner
    get cleaner_booking_path(@booking)
    assert_select "form[action=?] button[disabled]", start_cleaner_booking_path(@booking), text: "Start Cleaning"
    assert_includes response.body, "Cleaning can only be started on the scheduled day."

    travel_to(@starts_at - 11.minutes) do
      get cleaner_booking_path(@booking)
      assert_select "form[action=?] button:not([disabled])", start_cleaner_booking_path(@booking)
      assert_includes response.body, "Host approval required"
      assert_select "main[data-booking-deadline-delay-value='60000']"
    end

    travel_to(@starts_at - 10.minutes) do
      get cleaner_booking_path(@booking)
      assert_not_includes response.body, "Host approval required"
      assert_no_difference "CleaningStartRequest.count" do
        patch start_cleaner_booking_path(@booking)
      end
      assert @booking.reload.in_progress?
    end
  end

  test "the host sees the request and approves it while a duplicate start request is blocked" do
    sign_in @cleaner
    travel_to(@starts_at - 31.minutes) { patch start_cleaner_booking_path(@booking) }
    start_request = @booking.cleaning_start_requests.sole
    travel_to(@starts_at) do
      get cleaner_booking_path(@booking)
      assert_select "form[action=?] button[disabled]", start_cleaner_booking_path(@booking)
      assert_includes response.body, "Waiting for host approval"
      assert_no_difference "CleaningStartRequest.count" do
        patch start_cleaner_booking_path(@booking)
      end
      assert @booking.reload.accepted?

      sign_out @cleaner
      sign_in @host
      get host_bookings_path
      assert_select "a[href=?]", host_booking_path(@booking), text: /Cleaning start request/
      get host_booking_path(@booking)
      assert_select "section[aria-labelledby=cleaning-start-request]", text: /Morgan Lee.*Hilltop Loft.*31 minutes early/m
      assert_select "form[action=?] button", decline_start_host_booking_path(@booking, request_id: start_request.id), text: "Decline"
      patch approve_start_host_booking_path(@booking, request_id: start_request.id), params: { status: "completed" }
      assert_redirected_to host_booking_path(@booking)
      assert @booking.reload.in_progress?
      assert_equal Time.current, @booking.started_at

      sign_out @host
      sign_in @cleaner
      get cleaner_booking_path(@booking)
      assert_includes response.body, "Start request approved"
    end
  end

  test "only the assigned cleaner can start and only the booking host can approve or refuse" do
    sign_in create_user(:cleaner, "other-lifecycle-cleaner@example.test")
    travel_to(@starts_at - 31.minutes) do
      patch start_cleaner_booking_path(@booking)
      assert_response :not_found
      assert_empty @booking.cleaning_start_requests
    end

    travel_to(@starts_at - 31.minutes) { @booking.start! }
    start_request = @booking.cleaning_start_requests.sole
    other_host = create_user(:host, "other-lifecycle-host@example.test")
    travel_to(@starts_at) do
      sign_in other_host
      patch approve_start_host_booking_path(@booking, request_id: start_request.id)
      assert_response :not_found
      sign_in other_host
      patch decline_start_host_booking_path(@booking, request_id: start_request.id)
      assert_response :not_found
    end
    assert start_request.reload.pending?
  end

  test "a declined start is visible to the cleaner and can be requested again" do
    travel_to(@starts_at - 31.minutes) { @booking.start! }
    first = @booking.cleaning_start_requests.sole
    sign_in @host
    travel_to(@starts_at + 31.minutes) do
      patch decline_start_host_booking_path(@booking, request_id: first.id)
      assert_redirected_to host_booking_path(@booking)
      assert first.reload.declined?
      assert @booking.reload.accepted?

      sign_out @host
      sign_in @cleaner
      get cleaner_booking_path(@booking)
      assert_includes response.body, "Start request declined"
      assert_select "form[action=?] button:not([disabled])", start_cleaner_booking_path(@booking)
      patch start_cleaner_booking_path(@booking)
      assert_equal 1, @booking.cleaning_start_requests.pending.count
      assert_equal 2, @booking.cleaning_start_requests.count
    end
  end

  test "the host can cancel exactly four hours ahead but not inside that cutoff" do
    sign_in @host
    travel_to(@starts_at - 4.hours + 1.second) do
      patch cancel_host_booking_path(@booking)
      assert_equal I18n.t("bookings.cancellation.policy_message"), flash[:alert]
      assert @booking.reload.accepted?
    end
    travel_to(@starts_at - 4.hours) do
      get host_booking_path(@booking)
      assert_select "form[action=?] button", cancel_host_booking_path(@booking), text: "Cancel Booking"
      patch cancel_host_booking_path(@booking)
    end
    assert @booking.reload.cancelled?
  end

  test "only the assigned cleaner can cancel an accepted booking and the cutoff is enforced" do
    sign_in create_user(:cleaner, "other-lifecycle-cleaner@example.test")
    patch cancel_cleaner_booking_path(@booking)
    assert_response :not_found

    sign_in @cleaner
    travel_to(@starts_at - 5.minutes + 1.second) do
      get cleaner_booking_path(@booking)
      message = I18n.t("bookings.cancellation.cleaner_policy_message")
      assert_includes response.body, message
      assert_select "form[action=?]", cancel_cleaner_booking_path(@booking), count: 0
      patch cancel_cleaner_booking_path(@booking)
      assert_equal message, flash[:alert]
      assert @booking.reload.accepted?
    end
    travel_to(@starts_at - 5.minutes) do
      get cleaner_booking_path(@booking)
      assert_select "form[action=?] button", cancel_cleaner_booking_path(@booking), text: "Cancel Booking"
      patch cancel_cleaner_booking_path(@booking)
    end
    assert @booking.reload.cancelled?
  end

  test "the cleaner sees Cleaning Done at the deadline before automatic completion persists" do
    sign_in @cleaner
    travel_to(@booking.ends_at) do
      get cleaner_booking_path(@booking)
      assert_includes response.body, "Cleaning Done"
      assert_select "main[data-booking-deadline-retry-value=true]"
      assert_select "form[action=?]", start_cleaner_booking_path(@booking), count: 0
      patch start_cleaner_booking_path(@booking)
      assert_match "scheduled cleaning time has ended", flash[:alert]
    end
    assert @booking.reload.accepted?
  end

  test "the host can review a manually completed cleaning" do
    travel_to(@starts_at) do
      @booking.start!
      @booking.tasks.each(&:complete!)
      @booking.complete!
    end

    sign_in @host
    post review_host_booking_path(@booking), params: { review: { rating: 5, comment: "Spotless." } }
    assert_redirected_to host_booking_path(@booking)
    assert_equal 5, @booking.reload.review.rating
    assert @booking.completed_manual?
  end

  test "only the booking host can review an automatic completion and can report a no-show" do
    travel_to(@booking.ends_at) { CompleteBookingJob.perform_now(@booking.id) }
    sign_in create_user(:host, "other-lifecycle-host@example.test")
    assert_no_difference "Review.count" do
      post review_host_booking_path(@booking), params: { review: { rating: 1 } }
      assert_response :not_found
    end

    sign_in @host
    get host_booking_path(@booking)
    assert_includes response.body, "Cleaning Done"
    assert_select "main[data-controller=booking-deadline]", count: 0
    assert_select "form[action=?]", review_host_booking_path(@booking)
    assert_difference "Review.count", 1 do
      post review_host_booking_path(@booking), params: { review: { rating: 1, comment: "The cleaner did not arrive." } }
    end
    follow_redirect!
    assert_select "section[aria-labelledby=booking-review-heading]", text: /1 \/ 5.*The cleaner did not arrive\./m
    assert_nil @booking.reload.started_at
  end
end
