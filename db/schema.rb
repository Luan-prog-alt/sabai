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

ActiveRecord::Schema[8.1].define(version: 2026_12_10_150200) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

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
    t.index ["cleaner_id", "starts_at", "ends_at"], name: "index_bookings_on_cleaner_id_and_starts_at_and_ends_at"
    t.index ["cleaner_id"], name: "index_bookings_on_cleaner_id"
    t.index ["property_id", "starts_at", "ends_at"], name: "index_bookings_on_property_id_and_starts_at_and_ends_at"
    t.index ["property_id"], name: "index_bookings_on_property_id"
    t.index ["status"], name: "index_bookings_on_status"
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
    t.index ["booking_id"], name: "index_job_posts_on_booking_id", unique: true
    t.index ["property_id"], name: "index_job_posts_on_property_id"
    t.index ["status", "starts_at"], name: "index_job_posts_on_status_and_starts_at"
    t.check_constraint "suggested_price > 0", name: "job_posts_suggested_price_positive"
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
    t.index ["geographic_area_id"], name: "index_properties_on_geographic_area_id"
    t.index ["user_id"], name: "index_properties_on_user_id"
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
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "availabilities", "users"
  add_foreign_key "bookings", "properties"
  add_foreign_key "bookings", "users", column: "cleaner_id"
  add_foreign_key "cleaner_service_areas", "geographic_areas"
  add_foreign_key "cleaner_service_areas", "users", column: "cleaner_id"
  add_foreign_key "job_applications", "job_posts", on_delete: :cascade
  add_foreign_key "job_applications", "users", column: "cleaner_id", on_delete: :cascade
  add_foreign_key "job_posts", "bookings", on_delete: :nullify
  add_foreign_key "job_posts", "properties", on_delete: :cascade
  add_foreign_key "properties", "geographic_areas"
  add_foreign_key "properties", "users"
  add_foreign_key "reviews", "bookings"
  add_foreign_key "tasks", "bookings", on_delete: :cascade
end
