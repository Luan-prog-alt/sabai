require "test_helper"
require_relative "../support/booking_test_helpers"

class NotificationsTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @today = Date.new(2030, 1, 29)
    travel_to(@today.in_time_zone + 8.hours)
    @host = create_user(:host, "notifications-host@example.test", name: "Ana Host")
    @other_host = create_user(:host, "notifications-other-host@example.test", name: "Bruno Host")
    @cleaner = create_user(:cleaner, "notifications-cleaner@example.test", name: "Carla Cleaner", price_per_cleaning: 150)
    @admin = create_user(:admin, "notifications-admin@example.test", name: "Admin User")
    @property = create_property(
      @host,
      name: "Secret Penthouse Name",
      use_structured_address: true,
      country_code: "BR",
      postal_code: "22410002",
      state: "RJ",
      city: "Rio de Janeiro",
      neighborhood: "Ipanema",
      street: "Rua Visconde de Pirajá",
      street_number: "4598",
      address_complement: "Apto 802",
      access_instructions: "Keypad 9988"
    )
    @other_property = create_property(@other_host, name: "Other Host Villa", neighborhood: "Leblon")
    (0..6).each { |weekday| create_availability(@cleaner, weekday) }

    @booking = request_booking(
      host: @host,
      cleaner: @cleaner,
      property: @property,
      starts_at: (@today + 1).in_time_zone + 12.hours,
      ends_at: (@today + 1).in_time_zone + 14.hours
    )
    @other_booking = request_booking(
      host: @other_host,
      cleaner: @cleaner,
      property: @other_property,
      starts_at: (@today + 2).in_time_zone + 12.hours,
      ends_at: (@today + 2).in_time_zone + 14.hours
    )
    @job_post = JobPost.create!(
      property: @property,
      starts_at: (@today + 3).in_time_zone + 12.hours,
      ends_at: (@today + 3).in_time_zone + 14.hours,
      suggested_price: 160,
      status: :open
    )
    @application = JobApplication.submit!(job_post: @job_post, cleaner: @cleaner, proposed_price: 150)
    Notification.delete_all
  end

  test "requires authentication and blocks admin without impersonation" do
    notification = Notification.notify!(recipient: @host, actor: @cleaner, notifiable: @booking,
                                        event_key: "booking_accepted")

    get notifications_path
    assert_redirected_to new_user_session_path
    patch read_notification_path(notification)
    assert_redirected_to new_user_session_path
    patch read_all_notifications_path
    assert_redirected_to new_user_session_path

    sign_in @admin
    get notifications_path
    assert_redirected_to root_path
    patch read_notification_path(notification)
    assert_redirected_to root_path
    patch read_all_notifications_path
    assert_redirected_to root_path
    assert notification.reload.unread?
  end

  test "respects effective user during QA impersonation and revokes access after leaving" do
    host_notification = Notification.notify!(recipient: @host, actor: @cleaner, notifiable: @booking,
                                             event_key: "booking_accepted")
    other_notification = Notification.notify!(recipient: @other_host, actor: @cleaner, notifiable: @other_booking,
                                              event_key: "booking_accepted")

    sign_in @admin
    post admin_impersonation_path, params: { impersonation: { email: @host.email } }
    assert_redirected_to host_bookings_path

    get notifications_path
    assert_response :success
    assert_select "[data-notification-id='#{host_notification.id}']"
    assert_select "[data-notification-id='#{other_notification.id}']", count: 0

    patch read_notification_path(other_notification)
    assert_response :not_found
    assert other_notification.reload.unread?

    patch read_notification_path(host_notification)
    assert_redirected_to notifications_path
    assert host_notification.reload.read?

    delete impersonation_path
    assert_redirected_to admin_qa_path

    get notifications_path
    assert_redirected_to root_path
  end

  test "isolates notifications per user, marks single or all read via PATCH, and rejects arbitrary redirect URLs" do
    host_first = Notification.notify!(recipient: @host, actor: @cleaner, notifiable: @booking,
                                      event_key: "booking_accepted")
    host_second = Notification.notify!(recipient: @host, actor: @cleaner, notifiable: @application,
                                       event_key: "job_application_submitted")
    other_host_notification = Notification.notify!(recipient: @other_host, actor: @cleaner, notifiable: @other_booking,
                                                   event_key: "booking_declined")
    cleaner_notification = Notification.notify!(recipient: @cleaner, actor: @host, notifiable: @booking,
                                                event_key: "booking_requested")

    sign_in @host
    get notifications_path
    assert_response :success
    assert_select "p", text: "2 unread notifications"
    assert_select "[data-notification-id='#{host_first.id}'][data-read='false']"
    assert_select "[data-notification-id='#{host_second.id}'][data-read='false']"
    assert_select "[data-notification-id='#{other_host_notification.id}']", count: 0
    assert_select "[data-notification-id='#{cleaner_notification.id}']", count: 0

    patch read_notification_path(other_host_notification)
    assert_response :not_found
    assert other_host_notification.reload.unread?

    patch read_notification_path(cleaner_notification)
    assert_response :not_found
    assert cleaner_notification.reload.unread?

    patch read_notification_path(
      host_first,
      params: { open: 1, redirect_to: "https://evil.example/phish", return_to: admin_root_path }
    )
    assert_response :see_other
    assert_redirected_to host_booking_path(@booking)
    assert host_first.reload.read?
    assert host_second.reload.unread?

    patch read_all_notifications_path
    assert_response :see_other
    assert_redirected_to notifications_path
    assert host_second.reload.read?
    assert other_host_notification.reload.unread?
    assert cleaner_notification.reload.unread?

    get "/notifications/#{host_first.id}/read"
    assert_response :not_found
  end

  test "redirects job board notifications safely and falls back cleanly when notifiable is deleted" do
    job_notification = Notification.notify!(recipient: @host, actor: @cleaner, notifiable: @application,
                                            event_key: "job_application_submitted")
    booking_notification = Notification.notify!(recipient: @host, actor: @cleaner, notifiable: @booking,
                                                event_key: "booking_started")

    sign_in @host
    patch read_notification_path(job_notification, params: { open: 1 })
    assert_redirected_to host_job_post_path(@job_post)

    @booking.destroy!
    get notifications_path
    assert_response :success
    assert_select "[data-notification-id='#{booking_notification.id}']", text: /This item is no longer available\./

    patch read_notification_path(booking_notification, params: { open: 1 })
    assert_redirected_to host_bookings_path
    assert booking_notification.reload.read?
  end

  test "enforces cleaner address privacy in bell and full page across pending, accepted, completed, cancelled and legacy bookings" do
    legacy_property = create_property(
      @host,
      name: "Legacy Hideaway",
      address: "Rua das Flores 120 apto 301",
      neighborhood: "Laranjeiras",
      access_instructions: "Legacy gate 5511"
    )
    completed_booking = request_booking(
      host: @host, cleaner: @cleaner, property: legacy_property,
      starts_at: (@today + 4).in_time_zone + 10.hours,
      ends_at: (@today + 4).in_time_zone + 11.hours
    ).accept!
    completed_booking.update_columns(status: "completed", completed_at: Time.current)

    cancelled_booking = request_booking(
      host: @host, cleaner: @cleaner, property: @property,
      starts_at: (@today + 5).in_time_zone + 10.hours,
      ends_at: (@today + 5).in_time_zone + 11.hours
    )
    cancelled_booking.cancel!(actor: @host)

    @booking.accept!
    start_request = CleaningStartRequest.create!(booking: @booking, requested_at: Time.current)

    pending_notification = Notification.notify!(recipient: @cleaner, actor: @host, notifiable: @booking,
                                                event_key: "booking_requested")
    approved_notification = Notification.notify!(recipient: @cleaner, actor: @host, notifiable: start_request,
                                                 event_key: "start_request_approved")
    completed_notification = Notification.notify!(recipient: @cleaner, actor: @host, notifiable: completed_booking,
                                                  event_key: "booking_requested")
    cancelled_notification = Notification.notify!(recipient: @cleaner, actor: @host, notifiable: cancelled_booking,
                                                  event_key: "booking_cancelled_by_host")
    rejected_notification = Notification.notify!(recipient: @cleaner, actor: @host, notifiable: @application,
                                                 event_key: "job_application_rejected")

    forbidden_fragments = [
      "Rua Visconde de Pirajá", "4598", "Apto 802", "Keypad 9988", "Secret Penthouse Name",
      "Rua das Flores", "apto 301", "Legacy gate 5511", "Legacy Hideaway"
    ]

    sign_in @cleaner

    get notifications_path
    assert_response :success
    [pending_notification, approved_notification, cancelled_notification, rejected_notification].each do |notice|
      assert_select "main [data-notification-id='#{notice.id}']", text: /Ipanema/
      assert_select ".sabai-notifications-panel [data-notification-id='#{notice.id}']", text: /Ipanema/
    end
    assert_select "main [data-notification-id='#{completed_notification.id}']", text: /Laranjeiras/
    assert_select ".sabai-notifications-panel [data-notification-id='#{completed_notification.id}']", text: /Laranjeiras/
    forbidden_fragments.each do |fragment|
      assert_not_includes response.body, fragment
    end

    get cleaner_requests_path
    assert_response :success
    assert_select ".sabai-notifications-panel .sabai-notification-item", minimum: 1
    forbidden_fragments.each do |fragment|
      assert_not_includes response.body, fragment
    end

    patch read_notification_path(approved_notification, params: { open: 1 })
    assert_redirected_to cleaner_booking_path(@booking)
    follow_redirect!
    assert_response :success
    assert_includes response.body, "Rua Visconde de Pirajá"
    assert_includes response.body, "Keypad 9988"

    patch read_notification_path(rejected_notification, params: { open: 1 })
    assert_redirected_to cleaner_job_path(@job_post)
  end

  test "renders topbar bell with empty state, 5-item cap, badge formatting, and return-to-page on mark all" do
    get root_path
    assert_select ".sabai-notifications", count: 0

    sign_in @admin
    get admin_root_path
    assert_response :success
    assert_select ".sabai-notifications", count: 0
    sign_out @admin

    sign_in @host
    get host_bookings_path
    assert_response :success
    assert_select ".sabai-profile > .sabai-search-box + .sabai-notifications + .sabai-profile-account"
    assert_select ".sabai-notifications-badge", count: 0
    assert_select ".sabai-notifications-panel h2", text: "Notifications"
    assert_select ".sabai-notifications-panel .sabai-notifications-empty", text: /You're all caught up!/
    assert_select ".sabai-notifications-panel .sabai-notifications-mark-all", count: 0
    assert_select ".sabai-notifications-panel a[href=?]", notifications_path, text: "View all notifications"

    oldest_read = Notification.notify!(recipient: @host, actor: @cleaner, notifiable: @booking,
                                       event_key: "booking_accepted")
    oldest_read.mark_as_read!
    5.times do
      Notification.notify!(recipient: @host, actor: @cleaner, notifiable: @booking, event_key: "booking_started")
    end
    newest_read = Notification.notify!(recipient: @host, actor: @cleaner, notifiable: @booking,
                                       event_key: "booking_completed")
    newest_read.mark_as_read!

    get host_bookings_path
    assert_response :success
    assert_select ".sabai-notifications-badge", text: "5"
    assert_select ".sabai-notifications-panel .sabai-notification-item", count: 5
    assert_select ".sabai-notifications-panel .sabai-notification-item[data-notification-id='#{oldest_read.id}']",
                  count: 0
    assert_select ".sabai-notifications-panel .sabai-notification-item.is-unread .sabai-notification-dot", count: 4
    assert_select ".sabai-notifications-panel .sabai-notification-item[data-notification-id='#{newest_read.id}'][data-read='true']"
    assert_select ".sabai-notifications-panel .sabai-notifications-mark-all", text: "Mark all as read"
    assert_equal 5, @host.notifications.unread.count

    patch read_all_notifications_path, headers: { "HTTP_REFERER" => host_bookings_url }
    assert_redirected_to host_bookings_url
    assert_equal 0, @host.notifications.unread.count

    now = Time.current
    rows = 100.times.map do
      {
        recipient_id: @host.id,
        actor_id: @cleaner.id,
        notifiable_type: "Booking",
        notifiable_id: @booking.id,
        event_key: "booking_started",
        created_at: now,
        updated_at: now
      }
    end
    Notification.insert_all!(rows)

    get host_bookings_path
    assert_response :success
    assert_select ".sabai-notifications-badge", text: "99+"
    assert_select ".sabai-notifications-panel .sabai-notification-item", count: 5
  end

  test "renders topbar bell for cleaner dashboard and during QA impersonation" do
    cleaner_notice = Notification.notify!(recipient: @cleaner, actor: @host, notifiable: @booking,
                                          event_key: "booking_requested")

    sign_in @cleaner
    get cleaner_bookings_path
    assert_response :success
    assert_select ".sabai-profile > .sabai-search-box + .sabai-notifications + .sabai-profile-account"
    assert_select ".sabai-notifications-badge", text: "1"
    assert_select ".sabai-notifications-panel .sabai-notification-item[data-notification-id='#{cleaner_notice.id}']",
                  text: /Ipanema/
    assert_not_includes response.body, "Rua Visconde de Pirajá"
    assert_not_includes response.body, "Keypad 9988"
    assert cleaner_notice.reload.unread?

    sign_out @cleaner
    sign_in @admin
    post admin_impersonation_path, params: { impersonation: { email: @cleaner.email } }
    follow_redirect!
    assert_response :success
    assert_select ".sabai-notifications-badge", text: "1"
  end
end
