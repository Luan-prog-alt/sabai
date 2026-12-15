require "test_helper"
require_relative "../support/booking_test_helpers"

class NotificationTest < ActiveSupport::TestCase
  include BookingTestHelpers

  setup do
    @today = Date.new(2030, 1, 29)
    travel_to(@today.in_time_zone + 8.hours)
    @host = create_user(:host, "notif-host@example.test", name: "Ana Host")
    @other_host = create_user(:host, "notif-other-host@example.test", name: "Bruno Host")
    @cleaner = create_user(:cleaner, "notif-cleaner@example.test", name: "Carla Cleaner", price_per_cleaning: 120)
    @other_cleaner = create_user(:cleaner, "notif-other-cleaner@example.test", name: "Diego Cleaner")
    @admin = create_user(:admin, "notif-admin@example.test", name: "Admin User")
    @property = create_property(@host, name: "Ipanema Loft")
    (0..6).each { |weekday| create_availability(@cleaner, weekday) }

    @booking = request_booking(
      host: @host,
      cleaner: @cleaner,
      property: @property,
      starts_at: (@today + 1).in_time_zone + 12.hours,
      ends_at: (@today + 1).in_time_zone + 14.hours
    )
    @start_request = CleaningStartRequest.create!(booking: @booking, requested_at: Time.current)
    @job_post = JobPost.create!(
      property: @property,
      starts_at: (@today + 3).in_time_zone + 12.hours,
      ends_at: (@today + 3).in_time_zone + 14.hours,
      suggested_price: 140,
      status: :open
    )
    @application = JobApplication.submit!(job_post: @job_post, cleaner: @cleaner, proposed_price: 130)
    Notification.delete_all
  end

  test "supports all 13 approved events (7 for host and 6 for cleaner)" do
    assert_equal 7, Notification::HOST_EVENTS.size
    assert_equal 6, Notification::CLEANER_EVENTS.size
    assert_equal 13, Notification::EVENT_KEYS.size

    host_notifiables = {
      "booking_accepted" => @booking,
      "booking_declined" => @booking,
      "booking_cancelled_by_cleaner" => @booking,
      "booking_started" => @booking,
      "booking_completed" => @booking,
      "start_request_created" => @start_request,
      "job_application_submitted" => @application
    }
    cleaner_notifiables = {
      "booking_requested" => @booking,
      "job_application_accepted" => @application,
      "job_application_rejected" => @application,
      "booking_cancelled_by_host" => @booking,
      "start_request_approved" => @start_request,
      "start_request_declined" => @start_request
    }

    host_notifiables.each do |event_key, notifiable|
      notification = Notification.notify!(
        recipient: @host,
        actor: @cleaner,
        notifiable: notifiable,
        event_key: event_key,
        dedup_key: "host:#{event_key}"
      )
      assert notification.persisted?, "Expected #{event_key} to persist for host"
      assert notification.unread?
    end

    cleaner_notifiables.each do |event_key, notifiable|
      notification = Notification.notify!(
        recipient: @cleaner,
        actor: @host,
        notifiable: notifiable,
        event_key: event_key,
        dedup_key: "cleaner:#{event_key}"
      )
      assert notification.persisted?, "Expected #{event_key} to persist for cleaner"
      assert notification.unread?
    end

    assert_equal 13, Notification.count
  end

  test "validates event keys, recipient roles, notifiable types and rejects admin or self notifications" do
    assert_nil Notification.notify!(recipient: @admin, notifiable: @booking, event_key: "booking_accepted")
    assert_nil Notification.notify!(recipient: @host, actor: @host, notifiable: @booking, event_key: "booking_accepted")
    assert_nil Notification.notify!(recipient: nil, notifiable: @booking, event_key: "booking_accepted")
    assert_equal 0, Notification.count

    invalid_event = Notification.new(recipient: @host, notifiable: @booking, event_key: "payment_confirmed")
    assert_not invalid_event.valid?
    assert_includes invalid_event.errors[:event_key], "is not included in the list"

    wrong_role = Notification.new(recipient: @cleaner, notifiable: @booking, event_key: "booking_accepted")
    assert_not wrong_role.valid?
    assert_includes wrong_role.errors[:recipient], "must be a host for this notification"

    wrong_cleaner_role = Notification.new(recipient: @host, notifiable: @booking, event_key: "booking_requested")
    assert_not wrong_cleaner_role.valid?
    assert_includes wrong_cleaner_role.errors[:recipient], "must be a cleaner for this notification"

    wrong_notifiable = Notification.new(recipient: @host, notifiable: @job_post, event_key: "booking_accepted")
    assert_not wrong_notifiable.valid?
    assert_includes wrong_notifiable.errors[:notifiable_type], "is not included in the list"

    mismatched_notifiable = Notification.new(recipient: @host, notifiable: @application, event_key: "booking_accepted")
    assert_not mismatched_notifiable.valid?
    assert_includes mismatched_notifiable.errors[:notifiable_type], "must be Booking for booking_accepted"

    self_notification = Notification.new(recipient: @host, actor: @host, notifiable: @booking,
                                         event_key: "booking_accepted")
    assert_not self_notification.valid?
    assert_includes self_notification.errors[:actor], "cannot be the same user as recipient"
  end

  test "deduplicates notifications per recipient and dedup_key including inside transactions" do
    first = Notification.notify!(
      recipient: @host,
      actor: @cleaner,
      notifiable: @booking,
      event_key: "booking_accepted",
      dedup_key: "booking:#{@booking.id}:accepted"
    )
    duplicate = Notification.notify!(
      recipient: @host,
      actor: @cleaner,
      notifiable: @booking,
      event_key: "booking_accepted",
      dedup_key: "booking:#{@booking.id}:accepted"
    )
    different_recipient = Notification.notify!(
      recipient: @other_host,
      actor: @cleaner,
      notifiable: @booking,
      event_key: "booking_accepted",
      dedup_key: "booking:#{@booking.id}:accepted"
    )

    assert_equal first.id, duplicate.id
    assert_not_equal first.id, different_recipient.id
    assert_equal 2, Notification.count

    assert_raises(ActiveRecord::RecordNotUnique) do
      Notification.transaction(requires_new: true) do
        Notification.insert_all!([
          {
            recipient_id: @host.id,
            notifiable_type: "Booking",
            notifiable_id: @booking.id,
            event_key: "booking_accepted",
            dedup_key: "booking:#{@booking.id}:accepted",
            created_at: Time.current,
            updated_at: Time.current
          }
        ])
      end
    end

    assert_no_difference -> { Notification.count } do
      Notification.transaction do
        result = Notification.notify!(
          recipient: @host,
          actor: @cleaner,
          notifiable: @booking,
          event_key: "booking_accepted",
          dedup_key: "booking:#{@booking.id}:accepted"
        )
        assert_equal first.id, result.id
        assert_equal 2, Notification.count
      end
    end

    subsequent = Notification.transaction do
      duplicate_inside_tx = Notification.notify!(
        recipient: @host,
        actor: @cleaner,
        notifiable: @booking,
        event_key: "booking_accepted",
        dedup_key: "booking:#{@booking.id}:accepted"
      )
      assert_equal first.id, duplicate_inside_tx.id

      Notification.notify!(
        recipient: @host,
        actor: @cleaner,
        notifiable: @booking,
        event_key: "booking_started",
        dedup_key: "booking:#{@booking.id}:started"
      )
    end
    assert subsequent.persisted?
    assert_equal 3, Notification.count
  end

  test "tracks read state idempotently and marks all unread notifications in scope" do
    first = Notification.notify!(recipient: @host, actor: @cleaner, notifiable: @booking, event_key: "booking_accepted")
    second = Notification.notify!(recipient: @host, actor: @cleaner, notifiable: @booking, event_key: "booking_started")
    other = Notification.notify!(recipient: @cleaner, actor: @host, notifiable: @booking, event_key: "booking_requested")

    first_read_time = Time.current
    first.mark_as_read!(at: first_read_time)
    assert first.read?
    assert_not first.unread?

    travel_to(@today.in_time_zone + 9.hours)
    first.mark_as_read!
    assert_equal first_read_time.to_i, first.reload.read_at.to_i

    @host.notifications.mark_all_as_read!
    assert second.reload.read?
    assert other.reload.unread?
  end

  test "handles deleted notifiables and actors gracefully without storing sensitive fields" do
    %w[address address_complement access_instructions body message].each do |forbidden_column|
      assert_not_includes Notification.column_names, forbidden_column
    end

    ephemeral_actor = create_user(:cleaner, "ephemeral-actor@example.test")
    notification = Notification.notify!(
      recipient: @host,
      actor: ephemeral_actor,
      notifiable: @application,
      event_key: "job_application_submitted"
    )

    @application.destroy!
    ephemeral_actor.destroy!
    notification.reload

    assert_nil notification.notifiable
    assert_nil notification.actor
    assert_nil notification.target_booking
    assert_nil notification.target_job_post
    assert notification.mark_as_read!.read?
  end
end
