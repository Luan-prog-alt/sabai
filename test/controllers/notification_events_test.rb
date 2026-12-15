require "test_helper"
require_relative "../support/booking_test_helpers"

class NotificationEventsTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @today = Date.new(2030, 1, 29)
    travel_to(@today.in_time_zone + 8.hours)
    @host = create_user(:host, "events-host@example.test", name: "Ana Host")
    @other_host = create_user(:host, "events-other-host@example.test", name: "Bruno Host")
    @cleaner = create_user(:cleaner, "events-cleaner@example.test", name: "Carla Cleaner", price_per_cleaning: 140)
    @other_cleaner = create_user(:cleaner, "events-other-cleaner@example.test", name: "Diego Cleaner",
                                 price_per_cleaning: 130)
    @property = create_property(
      @host,
      name: "Ocean View Penthouse",
      use_structured_address: true,
      country_code: "BR",
      postal_code: "22410002",
      state: "RJ",
      city: "Rio de Janeiro",
      neighborhood: "Ipanema",
      street: "Rua Visconde de Pirajá",
      street_number: "4598",
      address_complement: "Apto 901",
      access_instructions: "Vault code 7744"
    )
    (0..6).each do |weekday|
      create_availability(@cleaner, weekday)
      create_availability(@other_cleaner, weekday)
    end
  end

  test "notifies cleaner on single and bulk direct booking requests and rolls back notifications on failed bulk" do
    sign_in @host
    starts_at = (@today + 1).in_time_zone + 10.hours
    ends_at = starts_at + 2.hours

    assert_difference -> { Notification.count }, 1 do
      post host_property_bookings_path(@property), params: {
        booking: { cleaner_id: @cleaner.id, starts_at: starts_at.iso8601, ends_at: ends_at.iso8601, note: "Fresh towels" }
      }
    end

    booking = Booking.order(:id).last
    notification = Notification.sole
    assert_equal [@cleaner.id, @host.id, booking, "booking_requested", "booking:#{booking.id}:requested"],
                 [notification.recipient_id, notification.actor_id, notification.notifiable,
                  notification.event_key, notification.dedup_key]
    assert_empty @host.notifications
    assert_empty @other_host.notifications

    sign_out @host
    sign_in @cleaner
    get notifications_path
    assert_response :success
    assert_select "[data-notification-id='#{notification.id}']", text: /Ipanema/
    assert_not_includes response.body, "Rua Visconde de Pirajá"
    assert_not_includes response.body, "4598"
    assert_not_includes response.body, "Apto 901"
    assert_not_includes response.body, "Vault code 7744"
    assert_not_includes response.body, "Ocean View Penthouse"

    patch read_notification_path(notification, params: { open: 1 })
    assert_redirected_to cleaner_booking_path(booking)
    assert notification.reload.read?

    sign_out @cleaner
    sign_in @host

    bulk_day_one = (@today + 2).in_time_zone + 10.hours
    bulk_day_two = (@today + 3).in_time_zone + 10.hours
    assert_no_difference ["Booking.count", "Notification.count"] do
      post bulk_host_property_bookings_path(@property), params: {
        cleanings: [
          { starts_at: bulk_day_one.iso8601, ends_at: (bulk_day_one + 2.hours).iso8601, cleaner_id: @cleaner.id, note: "" },
          { starts_at: bulk_day_two.iso8601, ends_at: (bulk_day_two + 2.hours).iso8601, cleaner_id: 999_999, note: "" }
        ]
      }, as: :json
    end
    assert_response :unprocessable_entity

    assert_difference -> { Notification.count }, 2 do
      post bulk_host_property_bookings_path(@property), params: {
        cleanings: [
          { starts_at: bulk_day_one.iso8601, ends_at: (bulk_day_one + 2.hours).iso8601, cleaner_id: @cleaner.id, note: "" },
          { starts_at: bulk_day_two.iso8601, ends_at: (bulk_day_two + 2.hours).iso8601, cleaner_id: @other_cleaner.id, note: "" }
        ]
      }, as: :json
    end
    assert_response :success
    assert_equal 2, @cleaner.notifications.where(event_key: "booking_requested").count
    assert_equal 1, @other_cleaner.notifications.where(event_key: "booking_requested").count
  end

  test "notifies host on accepted, started, manual completion and automatic completion without duplicates or invalid transitions" do
    booking = request_booking(
      host: @host, cleaner: @cleaner, property: @property,
      starts_at: (@today + 1).in_time_zone + 10.hours,
      ends_at: (@today + 1).in_time_zone + 12.hours
    )
    auto_booking = request_booking(
      host: @host, cleaner: @other_cleaner, property: @property,
      starts_at: (@today + 2).in_time_zone + 10.hours,
      ends_at: (@today + 2).in_time_zone + 12.hours
    )
    Notification.delete_all

    sign_in @cleaner
    assert_difference -> { @host.notifications.count }, 1 do
      patch accept_cleaner_booking_path(booking)
    end
    accepted_notification = @host.notifications.find_by!(event_key: "booking_accepted")
    assert_equal [@cleaner.id, booking, "booking:#{booking.id}:accepted"],
                 [accepted_notification.actor_id, accepted_notification.notifiable, accepted_notification.dedup_key]

    assert_no_difference -> { Notification.count } do
      patch start_cleaner_booking_path(booking)
    end
    assert booking.reload.accepted?

    travel_to(booking.starts_at)
    assert_difference -> { @host.notifications.count }, 1 do
      patch start_cleaner_booking_path(booking)
    end
    started_notification = @host.notifications.find_by!(event_key: "booking_started")
    assert_equal [@cleaner.id, booking, "booking:#{booking.id}:started"],
                 [started_notification.actor_id, started_notification.notifiable, started_notification.dedup_key]

    assert_no_difference -> { Notification.count } do
      patch complete_cleaner_booking_path(booking)
    end
    assert booking.reload.in_progress?

    booking.tasks.each(&:complete!)
    assert_difference -> { @host.notifications.count }, 1 do
      patch complete_cleaner_booking_path(booking)
    end
    manual_completed = @host.notifications.find_by!(event_key: "booking_completed", notifiable: booking)
    assert_equal [@cleaner.id, "booking:#{booking.id}:completed"], [manual_completed.actor_id, manual_completed.dedup_key]

    auto_booking.accept!
    Notification.delete_all

    travel_to(auto_booking.ends_at + 1.minute)
    assert_difference -> { @host.notifications.count }, 1 do
      CompleteBookingJob.perform_now(auto_booking.id)
    end
    auto_completed = @host.notifications.find_by!(event_key: "booking_completed", notifiable: auto_booking)
    assert_nil auto_completed.actor_id
    assert_equal "booking:#{auto_booking.id}:completed", auto_completed.dedup_key

    assert_no_difference -> { Notification.count } do
      CompleteBookingJob.perform_now(auto_booking.id)
    end
  end

  test "notifies on voluntary decline and cancellations while ignoring automatic expirations and invalid cancellations" do
    declined_booking = request_booking(
      host: @host, cleaner: @cleaner, property: @property,
      starts_at: (@today + 1).in_time_zone + 10.hours,
      ends_at: (@today + 1).in_time_zone + 11.hours
    )
    host_cancelled = request_booking(
      host: @host, cleaner: @cleaner, property: @property,
      starts_at: (@today + 1).in_time_zone + 12.hours,
      ends_at: (@today + 1).in_time_zone + 13.hours
    )
    cleaner_cancelled = request_booking(
      host: @host, cleaner: @cleaner, property: @property,
      starts_at: (@today + 1).in_time_zone + 14.hours,
      ends_at: (@today + 1).in_time_zone + 15.hours
    ).accept!
    too_late_to_cancel = request_booking(
      host: @host, cleaner: @other_cleaner, property: @property,
      starts_at: @today.in_time_zone + 10.hours,
      ends_at: @today.in_time_zone + 11.hours
    ).accept!
    expired_pending = request_booking(
      host: @host, cleaner: @other_cleaner, property: @property,
      starts_at: @today.in_time_zone + 12.hours,
      ends_at: @today.in_time_zone + 13.hours
    )
    Notification.delete_all

    sign_in @cleaner
    assert_difference -> { @host.notifications.count }, 1 do
      patch decline_cleaner_booking_path(declined_booking)
    end
    declined_notification = @host.notifications.find_by!(event_key: "booking_declined")
    assert_equal [@cleaner.id, declined_booking], [declined_notification.actor_id, declined_notification.notifiable]

    assert_difference -> { @host.notifications.count }, 1 do
      patch cancel_cleaner_booking_path(cleaner_cancelled)
    end
    cleaner_cancel_notification = @host.notifications.find_by!(event_key: "booking_cancelled_by_cleaner")
    assert_equal [@cleaner.id, cleaner_cancelled],
                 [cleaner_cancel_notification.actor_id, cleaner_cancel_notification.notifiable]
    assert_empty @cleaner.notifications

    sign_out @cleaner
    sign_in @host
    assert_difference -> { @cleaner.notifications.count }, 1 do
      patch cancel_host_booking_path(host_cancelled)
    end
    host_cancel_notification = @cleaner.notifications.find_by!(event_key: "booking_cancelled_by_host")
    assert_equal [@host.id, host_cancelled], [host_cancel_notification.actor_id, host_cancel_notification.notifiable]

    assert_no_difference -> { Notification.count } do
      patch cancel_host_booking_path(too_late_to_cancel)
    end
    assert too_late_to_cancel.reload.accepted?

    travel_to(expired_pending.starts_at + 1.minute)
    assert_no_difference -> { Notification.count } do
      ExpiredSchedule.close!
    end
    assert expired_pending.reload.declined?
  end

  test "notifies on start requests, allows a second legitimate request after decline, and avoids host self-notification on approval" do
    booking = request_booking(
      host: @host, cleaner: @cleaner, property: @property,
      starts_at: @today.in_time_zone + 14.hours,
      ends_at: @today.in_time_zone + 16.hours
    ).accept!
    Notification.delete_all

    sign_in @cleaner
    assert_difference -> { @host.notifications.count }, 1 do
      patch start_cleaner_booking_path(booking)
    end
    first_request = booking.cleaning_start_requests.sole
    first_created = @host.notifications.find_by!(event_key: "start_request_created", notifiable: first_request)
    assert_equal "start_request:#{first_request.id}:created", first_created.dedup_key
    assert_empty @host.notifications.where(event_key: "booking_started")

    sign_out @cleaner
    sign_in @host
    assert_difference -> { @cleaner.notifications.count }, 1 do
      patch decline_start_host_booking_path(booking, request_id: first_request.id)
    end
    declined_notice = @cleaner.notifications.find_by!(event_key: "start_request_declined", notifiable: first_request)
    assert_equal @host.id, declined_notice.actor_id

    assert_no_difference -> { Notification.count } do
      patch decline_start_host_booking_path(booking, request_id: first_request.id)
    end

    sign_out @host
    sign_in @cleaner
    assert_difference -> { @host.notifications.count }, 1 do
      patch start_cleaner_booking_path(booking)
    end
    second_request = booking.cleaning_start_requests.order(:id).last
    assert_not_equal first_request.id, second_request.id
    assert_equal 2, @host.notifications.where(event_key: "start_request_created").count

    sign_out @cleaner
    sign_in @host
    assert_difference -> { @cleaner.notifications.count }, 1 do
      assert_no_difference -> { @host.notifications.count } do
        patch approve_start_host_booking_path(booking, request_id: second_request.id)
      end
    end
    approved_notice = @cleaner.notifications.find_by!(event_key: "start_request_approved", notifiable: second_request)
    assert_equal @host.id, approved_notice.actor_id
    assert booking.reload.in_progress?
    assert_empty @host.notifications.where(event_key: "booking_started")
  end

  test "notifies job board applications, re-submissions, hire without duplicates, manual cancel and ignores expiration" do
    job_post = JobPost.create!(
      property: @property,
      starts_at: (@today + 3).in_time_zone + 12.hours,
      ends_at: (@today + 3).in_time_zone + 14.hours,
      suggested_price: 150,
      status: :open
    )

    sign_in @cleaner
    assert_difference -> { @host.notifications.count }, 1 do
      post apply_cleaner_job_path(job_post), params: { job_application: { proposed_price: 140, message: "Ready" } }
    end
    application = job_post.job_applications.find_by!(cleaner: @cleaner)
    assert_equal "job_application:#{application.id}:submitted:1",
                 @host.notifications.find_by!(event_key: "job_application_submitted").dedup_key

    assert_no_difference -> { Notification.count } do
      post apply_cleaner_job_path(job_post), params: { job_application: { proposed_price: 140, message: "Duplicate" } }
    end

    patch withdraw_cleaner_job_path(job_post)
    assert_difference -> { @host.notifications.count }, 1 do
      post apply_cleaner_job_path(job_post), params: { job_application: { proposed_price: 135, message: "Back" } }
    end
    assert_equal 2, @host.notifications.where(event_key: "job_application_submitted").count
    assert @host.notifications.exists?(dedup_key: "job_application:#{application.id}:submitted:2")

    sign_out @cleaner
    sign_in @other_cleaner
    assert_difference -> { @host.notifications.count }, 1 do
      post apply_cleaner_job_path(job_post), params: { job_application: { proposed_price: 145, message: "Available" } }
    end
    other_application = job_post.job_applications.find_by!(cleaner: @other_cleaner)

    sign_out @other_cleaner
    sign_in @host
    assert_no_difference -> { @host.notifications.count } do
      patch hire_application_host_job_post_path(job_post, application_id: application.id)
    end

    hired_booking = job_post.reload.booking
    assert_equal ["job_application_accepted"], @cleaner.notifications.pluck(:event_key)
    assert_equal ["job_application_rejected"], @other_cleaner.notifications.pluck(:event_key)
    assert_empty Notification.where(event_key: %w[booking_requested booking_accepted])
    assert_empty @other_host.notifications

    sign_out @host
    sign_in @cleaner
    accepted_notice = @cleaner.notifications.sole
    patch read_notification_path(accepted_notice, params: { open: 1 })
    assert_redirected_to cleaner_booking_path(hired_booking)
    follow_redirect!
    assert_response :success

    sign_out @cleaner
    sign_in @other_cleaner
    rejected_notice = @other_cleaner.notifications.sole
    get notifications_path
    assert_response :success
    assert_select "[data-notification-id='#{rejected_notice.id}']", text: /Ipanema/
    assert_not_includes response.body, "Rua Visconde de Pirajá"
    assert_not_includes response.body, "Ocean View Penthouse"

    patch read_notification_path(rejected_notice, params: { open: 1 })
    assert_redirected_to cleaner_job_path(job_post)
    follow_redirect!
    assert_response :success

    cancelled_post = JobPost.create!(
      property: @property,
      starts_at: (@today + 4).in_time_zone + 12.hours,
      ends_at: (@today + 4).in_time_zone + 14.hours,
      suggested_price: 150,
      status: :open
    )
    JobApplication.submit!(job_post: cancelled_post, cleaner: @other_cleaner, proposed_price: 140)
    Notification.delete_all

    sign_out @other_cleaner
    sign_in @host
    assert_difference -> { @other_cleaner.notifications.where(event_key: "job_application_rejected").count }, 1 do
      patch cancel_host_job_post_path(cancelled_post)
    end

    expired_post = JobPost.create!(
      property: @property,
      starts_at: (@today + 5).in_time_zone + 12.hours,
      ends_at: (@today + 5).in_time_zone + 14.hours,
      suggested_price: 150,
      status: :open
    )
    JobApplication.submit!(job_post: expired_post, cleaner: @other_cleaner, proposed_price: 140)
    Notification.delete_all

    travel_to(expired_post.starts_at + 1.minute)
    assert_no_difference -> { Notification.count } do
      ExpiredSchedule.close!
    end
    assert expired_post.reload.cancelled?
  end
end
