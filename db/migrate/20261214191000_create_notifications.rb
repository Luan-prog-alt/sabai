class CreateNotifications < ActiveRecord::Migration[8.1]
  EVENT_KEYS = %w[
    booking_accepted
    booking_declined
    booking_cancelled_by_cleaner
    booking_started
    booking_completed
    start_request_created
    job_application_submitted
    booking_requested
    job_application_accepted
    job_application_rejected
    booking_cancelled_by_host
    start_request_approved
    start_request_declined
  ].freeze

  def change
    create_table :notifications do |t|
      t.references :recipient, null: false, foreign_key: { to_table: :users, on_delete: :cascade }
      t.references :actor, null: true, foreign_key: { to_table: :users, on_delete: :nullify }
      t.references :notifiable, polymorphic: true, null: false
      t.string :event_key, null: false
      t.string :dedup_key
      t.datetime :read_at

      t.timestamps
    end

    add_index :notifications, %i[recipient_id read_at created_at], name: "index_notifications_on_recipient_read_created"
    add_index :notifications, %i[recipient_id created_at id], name: "index_notifications_on_recipient_recent"
    add_index :notifications, %i[recipient_id dedup_key],
              unique: true,
              where: "dedup_key IS NOT NULL",
              name: "index_notifications_on_recipient_and_dedup_key"
    add_check_constraint :notifications,
                         "event_key IN (#{EVENT_KEYS.map { |key| "'#{key}'" }.join(', ')})",
                         name: "notifications_event_key"
  end
end
