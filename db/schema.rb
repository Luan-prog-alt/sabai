# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_16_130000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"
  enable_extension "vector"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "availabilities", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.integer "wday", null: false
    t.time "starts_at", null: false
    t.time "ends_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "wday"], name: "index_availabilities_on_user_id_and_wday", unique: true
    t.index ["user_id"], name: "index_availabilities_on_user_id"
  end

  create_table "booking_messages", force: :cascade do |t|
    t.bigint "booking_id", null: false
    t.bigint "sender_id", null: false
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["booking_id", "created_at"], name: "index_booking_messages_on_booking_id_and_created_at"
    t.index ["sender_id"], name: "index_booking_messages_on_sender_id"
  end

  create_table "bookings", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "cleaner_id", null: false
    t.bigint "property_id", null: false
    t.datetime "starts_at", null: false
    t.datetime "ends_at", null: false
    t.string "status", default: "pending", null: false
    t.integer "price", null: false
    t.text "note"
    t.datetime "started_at"
    t.datetime "completed_at"
    t.string "completion_method"
    t.index ["cleaner_id", "starts_at", "ends_at"], name: "index_bookings_on_cleaner_id_and_starts_at_and_ends_at"
    t.index ["cleaner_id"], name: "index_bookings_on_cleaner_id"
    t.index ["ends_at"], name: "index_bookings_on_confirmed_ends_at", where: "((status)::text = ANY ((ARRAY['accepted'::character varying, 'in_progress'::character varying])::text[]))"
    t.index ["property_id", "starts_at", "ends_at"], name: "index_bookings_on_property_id_and_starts_at_and_ends_at"
    t.index ["property_id"], name: "index_bookings_on_property_id"
    t.index ["status"], name: "index_bookings_on_status"
    t.check_constraint "completion_method::text = ANY (ARRAY['manual'::character varying, 'automatic'::character varying]::text[])", name: "bookings_completion_method"
  end

  create_table "cleaner_service_areas", force: :cascade do |t|
    t.bigint "cleaner_id", null: false
    t.bigint "geographic_area_id", null: false
    t.boolean "primary", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cleaner_id", "geographic_area_id"], name: "idx_on_cleaner_id_geographic_area_id_50f9c92eea", unique: true
    t.index ["cleaner_id"], name: "index_cleaner_service_areas_on_primary_cleaner", unique: true, where: "\"primary\""
    t.index ["geographic_area_id"], name: "index_cleaner_service_areas_on_geographic_area_id"
  end

  create_table "cleaning_start_requests", force: :cascade do |t|
    t.bigint "booking_id", null: false
    t.string "status", default: "pending", null: false
    t.datetime "requested_at", null: false
    t.datetime "resolved_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["booking_id"], name: "index_cleaning_start_requests_on_booking_id"
    t.index ["booking_id"], name: "index_cleaning_start_requests_on_pending_booking", unique: true, where: "((status)::text = 'pending'::text)"
    t.check_constraint "status::text = ANY (ARRAY['pending'::character varying, 'approved'::character varying, 'declined'::character varying, 'expired'::character varying]::text[])", name: "cleaning_start_requests_status"
  end

  create_table "error_groups", force: :cascade do |t|
    t.string "fingerprint", null: false
    t.string "error_class", null: false
    t.string "source", default: "", null: false
    t.string "location", default: "", null: false
    t.boolean "handled", default: false, null: false
    t.integer "occurrences", default: 0, null: false
    t.datetime "first_seen_at", null: false
    t.datetime "last_seen_at", null: false
    t.index ["fingerprint"], name: "index_error_groups_on_fingerprint", unique: true
    t.index ["last_seen_at"], name: "index_error_groups_on_last_seen_at"
  end

  create_table "geographic_areas", force: :cascade do |t|
    t.string "country_code", limit: 2, null: false
    t.string "state", null: false
    t.string "city", null: false
    t.string "neighborhood", null: false
    t.string "normalized_state", null: false
    t.string "normalized_city", null: false
    t.string "normalized_neighborhood", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["country_code", "normalized_state", "normalized_city", "normalized_neighborhood"], name: "index_geographic_areas_on_identity", unique: true
  end

  create_table "impersonations", force: :cascade do |t|
    t.bigint "admin_id"
    t.bigint "user_id"
    t.datetime "started_at", null: false
    t.datetime "ended_at"
    t.index ["admin_id"], name: "index_impersonations_on_admin_id"
    t.index ["started_at"], name: "index_impersonations_on_started_at"
    t.index ["user_id"], name: "index_impersonations_on_user_id"
  end

  create_table "job_applications", force: :cascade do |t|
    t.bigint "job_post_id", null: false
    t.bigint "cleaner_id", null: false
    t.integer "proposed_price", null: false
    t.text "message"
    t.string "status", default: "pending", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cleaner_id"], name: "index_job_applications_on_cleaner_id"
    t.index ["job_post_id", "cleaner_id"], name: "index_job_applications_on_job_post_id_and_cleaner_id", unique: true
    t.index ["job_post_id"], name: "index_job_applications_on_job_post_id"
    t.check_constraint "proposed_price > 0", name: "job_applications_proposed_price_positive"
  end

  create_table "job_posts", force: :cascade do |t|
    t.bigint "property_id", null: false
    t.bigint "booking_id"
    t.datetime "starts_at", null: false
    t.datetime "ends_at", null: false
    t.integer "suggested_price", null: false
    t.text "note"
    t.string "status", default: "open", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "paid_at"
    t.index ["booking_id"], name: "index_job_posts_on_booking_id", unique: true
    t.index ["property_id"], name: "index_job_posts_on_property_id"
    t.index ["status", "starts_at"], name: "index_job_posts_on_status_and_starts_at"
    t.check_constraint "suggested_price > 0", name: "job_posts_suggested_price_positive"
  end

  create_table "knowledge_chunks", force: :cascade do |t|
    t.string "role", null: false
    t.string "digest", null: false
    t.string "embedding_model", null: false
    t.vector "embedding", limit: 1536, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["role", "embedding_model", "digest"], name: "index_knowledge_chunks_on_role_model_digest", unique: true
  end

  create_table "metric_rollups", force: :cascade do |t|
    t.datetime "bucket_at", null: false
    t.string "kind", null: false
    t.string "name", null: false
    t.string "dimension", default: "", null: false
    t.integer "count", default: 0, null: false
    t.bigint "sum_ms", default: 0, null: false
    t.integer "max_ms", default: 0, null: false
    t.integer "slow_count", default: 0, null: false
    t.index ["bucket_at", "kind", "name", "dimension"], name: "index_metric_rollups_on_bucket_and_key", unique: true
  end

  create_table "notifications", force: :cascade do |t|
    t.bigint "recipient_id", null: false
    t.bigint "actor_id"
    t.string "notifiable_type", null: false
    t.bigint "notifiable_id", null: false
    t.string "event_key", null: false
    t.string "dedup_key"
    t.datetime "read_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["actor_id"], name: "index_notifications_on_actor_id"
    t.index ["notifiable_type", "notifiable_id"], name: "index_notifications_on_notifiable"
    t.index ["recipient_id", "created_at", "id"], name: "index_notifications_on_recipient_recent"
    t.index ["recipient_id", "dedup_key"], name: "index_notifications_on_recipient_and_dedup_key", unique: true, where: "(dedup_key IS NOT NULL)"
    t.index ["recipient_id", "read_at", "created_at"], name: "index_notifications_on_recipient_read_created"
    t.index ["recipient_id"], name: "index_notifications_on_recipient_id"
    t.check_constraint "event_key::text = ANY (ARRAY['booking_accepted'::character varying, 'booking_declined'::character varying, 'booking_cancelled_by_cleaner'::character varying, 'booking_started'::character varying, 'booking_completed'::character varying, 'start_request_created'::character varying, 'job_application_submitted'::character varying, 'booking_requested'::character varying, 'job_application_accepted'::character varying, 'job_application_rejected'::character varying, 'booking_cancelled_by_host'::character varying, 'start_request_approved'::character varying, 'start_request_declined'::character varying]::text[])", name: "notifications_event_key"
  end

  create_table "properties", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "name", null: false
    t.string "address", null: false
    t.string "neighborhood", null: false
    t.integer "bedrooms", default: 1, null: false
    t.integer "bathrooms", default: 1, null: false
    t.text "notes"
    t.text "access_instructions"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.float "area_latitude"
    t.float "area_longitude"
    t.string "country_code"
    t.string "postal_code"
    t.string "state"
    t.string "city"
    t.string "street"
    t.string "street_number"
    t.string "address_complement"
    t.bigint "geographic_area_id"
    t.string "area_coordinate_source"
    t.string "virtual_tour_url", limit: 2048
    t.integer "check_in_minute", default: 900, null: false
    t.integer "check_out_minute", default: 660, null: false
    t.integer "cleaning_duration_minutes", default: 120, null: false
    t.integer "cleaning_buffer_minutes", default: 30, null: false
    t.text "cleaning_checklist"
    t.index ["geographic_area_id"], name: "index_properties_on_geographic_area_id"
    t.index ["user_id"], name: "index_properties_on_user_id"
    t.check_constraint "check_in_minute >= 0 AND check_in_minute <= 1439 AND check_out_minute >= 0 AND check_out_minute <= 1439", name: "properties_calendar_clock_minutes"
    t.check_constraint "cleaning_duration_minutes > 0 AND cleaning_buffer_minutes >= 0", name: "properties_calendar_cleaning_minutes"
  end

  create_table "reservations", force: :cascade do |t|
    t.bigint "property_id", null: false
    t.datetime "check_in_at", null: false
    t.datetime "check_out_at", null: false
    t.string "source", default: "demo", null: false
    t.string "demo_key"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["property_id", "check_in_at"], name: "index_reservations_on_property_id_and_check_in_at"
    t.index ["property_id", "demo_key"], name: "index_reservations_on_property_id_and_demo_key", unique: true
    t.check_constraint "check_out_at > check_in_at", name: "reservations_checkout_after_checkin"
    t.check_constraint "source::text = 'demo'::text", name: "reservations_demo_source"
  end

  create_table "reviews", force: :cascade do |t|
    t.bigint "booking_id", null: false
    t.integer "rating", null: false
    t.text "comment"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["booking_id"], name: "index_reviews_on_booking_id", unique: true
    t.check_constraint "rating >= 1 AND rating <= 5", name: "reviews_rating_range"
  end

  create_table "solid_cable_messages", force: :cascade do |t|
    t.binary "channel", null: false
    t.binary "payload", null: false
    t.datetime "created_at", null: false
    t.bigint "channel_hash", null: false
    t.index ["channel_hash"], name: "index_solid_cable_messages_on_channel_hash"
    t.index ["created_at"], name: "index_solid_cable_messages_on_created_at"
  end

  create_table "solid_queue_batch_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.bigint "batch_id", null: false
    t.datetime "created_at", null: false
    t.index ["batch_id"], name: "index_solid_queue_batch_executions_on_batch_id"
    t.index ["job_id"], name: "index_solid_queue_batch_executions_on_job_id", unique: true
  end

  create_table "solid_queue_batches", force: :cascade do |t|
    t.string "active_job_batch_id"
    t.string "description"
    t.text "on_finish"
    t.text "on_success"
    t.text "on_failure"
    t.text "metadata"
    t.integer "total_jobs", default: 0, null: false
    t.integer "completed_jobs", default: 0, null: false
    t.integer "failed_jobs", default: 0, null: false
    t.datetime "enqueued_at"
    t.datetime "finished_at"
    t.datetime "failed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["active_job_batch_id"], name: "index_solid_queue_batches_on_active_job_batch_id", unique: true
    t.index ["finished_at"], name: "index_solid_queue_batches_on_finished_at"
  end

  create_table "solid_queue_blocked_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.string "concurrency_key", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.index ["concurrency_key", "priority", "job_id"], name: "index_solid_queue_blocked_executions_for_release"
    t.index ["expires_at", "concurrency_key"], name: "index_solid_queue_blocked_executions_for_maintenance"
    t.index ["job_id"], name: "index_solid_queue_blocked_executions_on_job_id", unique: true
  end

  create_table "solid_queue_claimed_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.bigint "process_id"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_claimed_executions_on_job_id", unique: true
    t.index ["process_id", "job_id"], name: "index_solid_queue_claimed_executions_on_process_id_and_job_id"
  end

  create_table "solid_queue_failed_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.text "error"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_failed_executions_on_job_id", unique: true
  end

  create_table "solid_queue_jobs", force: :cascade do |t|
    t.string "queue_name", null: false
    t.string "class_name", null: false
    t.text "arguments"
    t.integer "priority", default: 0, null: false
    t.string "active_job_id"
    t.datetime "scheduled_at"
    t.datetime "finished_at"
    t.string "concurrency_key"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "batch_id"
    t.index ["active_job_id"], name: "index_solid_queue_jobs_on_active_job_id"
    t.index ["batch_id"], name: "index_solid_queue_jobs_on_batch_id"
    t.index ["class_name"], name: "index_solid_queue_jobs_on_class_name"
    t.index ["finished_at"], name: "index_solid_queue_jobs_on_finished_at"
    t.index ["queue_name", "finished_at"], name: "index_solid_queue_jobs_for_filtering"
    t.index ["scheduled_at", "finished_at"], name: "index_solid_queue_jobs_for_alerting"
  end

  create_table "solid_queue_pauses", force: :cascade do |t|
    t.string "queue_name", null: false
    t.datetime "created_at", null: false
    t.index ["queue_name"], name: "index_solid_queue_pauses_on_queue_name", unique: true
  end

  create_table "solid_queue_processes", force: :cascade do |t|
    t.string "kind", null: false
    t.datetime "last_heartbeat_at", null: false
    t.bigint "supervisor_id"
    t.integer "pid", null: false
    t.string "hostname"
    t.text "metadata"
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.index ["last_heartbeat_at"], name: "index_solid_queue_processes_on_last_heartbeat_at"
    t.index ["name", "supervisor_id"], name: "index_solid_queue_processes_on_name_and_supervisor_id", unique: true
    t.index ["supervisor_id"], name: "index_solid_queue_processes_on_supervisor_id"
  end

  create_table "solid_queue_ready_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_ready_executions_on_job_id", unique: true
    t.index ["priority", "job_id"], name: "index_solid_queue_poll_all"
    t.index ["queue_name", "priority", "job_id"], name: "index_solid_queue_poll_by_queue"
  end

  create_table "solid_queue_recurring_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "task_key", null: false
    t.datetime "run_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_recurring_executions_on_job_id", unique: true
    t.index ["task_key", "run_at"], name: "index_solid_queue_recurring_executions_on_task_key_and_run_at", unique: true
  end

  create_table "solid_queue_recurring_tasks", force: :cascade do |t|
    t.string "key", null: false
    t.string "schedule", null: false
    t.string "command", limit: 2048
    t.string "class_name"
    t.text "arguments"
    t.string "queue_name"
    t.integer "priority", default: 0
    t.boolean "static", default: true, null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_solid_queue_recurring_tasks_on_key", unique: true
    t.index ["static"], name: "index_solid_queue_recurring_tasks_on_static"
  end

  create_table "solid_queue_scheduled_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "scheduled_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_scheduled_executions_on_job_id", unique: true
    t.index ["scheduled_at", "priority", "job_id"], name: "index_solid_queue_dispatch_all"
  end

  create_table "solid_queue_semaphores", force: :cascade do |t|
    t.string "key", null: false
    t.integer "value", default: 1, null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expires_at"], name: "index_solid_queue_semaphores_on_expires_at"
    t.index ["key", "value"], name: "index_solid_queue_semaphores_on_key_and_value"
    t.index ["key"], name: "index_solid_queue_semaphores_on_key", unique: true
  end

  create_table "support_ticket_messages", force: :cascade do |t|
    t.bigint "support_ticket_id", null: false
    t.bigint "author_id", null: false
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["author_id"], name: "index_support_ticket_messages_on_author_id"
    t.index ["support_ticket_id"], name: "index_support_ticket_messages_on_support_ticket_id"
  end

  create_table "support_tickets", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "booking_id"
    t.string "category", null: false
    t.string "subject", null: false
    t.string "status", default: "open", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["booking_id"], name: "index_support_tickets_on_booking_id"
    t.index ["status", "updated_at"], name: "index_support_tickets_on_status_and_updated_at"
    t.index ["user_id"], name: "index_support_tickets_on_user_id"
  end

  create_table "tasks", force: :cascade do |t|
    t.bigint "booking_id", null: false
    t.string "description", null: false
    t.boolean "done", default: false, null: false
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["booking_id"], name: "index_tasks_on_booking_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at"
    t.datetime "remember_created_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "role", default: "host", null: false
    t.string "name", default: "", null: false
    t.boolean "active", default: true, null: false
    t.text "bio"
    t.text "neighborhoods"
    t.integer "price_per_cleaning", default: 0, null: false
    t.string "payout_plan", default: "standard", null: false
    t.float "area_latitude"
    t.float "area_longitude"
    t.string "area_coordinate_source"
    t.string "phone"
    t.string "address"
    t.string "postal_code"
    t.text "rg_number"
    t.text "cpf_number"
    t.text "passport_number"
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "availabilities", "users"
  add_foreign_key "booking_messages", "bookings"
  add_foreign_key "booking_messages", "users", column: "sender_id"
  add_foreign_key "bookings", "properties"
  add_foreign_key "bookings", "users", column: "cleaner_id"
  add_foreign_key "cleaner_service_areas", "geographic_areas"
  add_foreign_key "cleaner_service_areas", "users", column: "cleaner_id"
  add_foreign_key "cleaning_start_requests", "bookings"
  add_foreign_key "impersonations", "users", column: "admin_id", on_delete: :nullify
  add_foreign_key "impersonations", "users", on_delete: :nullify
  add_foreign_key "job_applications", "job_posts", on_delete: :cascade
  add_foreign_key "job_applications", "users", column: "cleaner_id", on_delete: :cascade
  add_foreign_key "job_posts", "bookings", on_delete: :nullify
  add_foreign_key "job_posts", "properties", on_delete: :cascade
  add_foreign_key "notifications", "users", column: "actor_id", on_delete: :nullify
  add_foreign_key "notifications", "users", column: "recipient_id", on_delete: :cascade
  add_foreign_key "properties", "geographic_areas"
  add_foreign_key "properties", "users"
  add_foreign_key "reservations", "properties"
  add_foreign_key "reviews", "bookings"
  add_foreign_key "solid_queue_batch_executions", "solid_queue_batches", column: "batch_id", on_delete: :cascade
  add_foreign_key "solid_queue_batch_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_blocked_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_claimed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_failed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_ready_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_recurring_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_scheduled_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "support_ticket_messages", "support_tickets"
  add_foreign_key "support_ticket_messages", "users", column: "author_id"
  add_foreign_key "support_tickets", "bookings", on_delete: :nullify
  add_foreign_key "support_tickets", "users"
  add_foreign_key "tasks", "bookings", on_delete: :cascade
end
