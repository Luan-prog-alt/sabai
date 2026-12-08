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

ActiveRecord::Schema[8.1].define(version: 2026_12_08_205441) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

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
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
  end

  add_foreign_key "availabilities", "users"
  add_foreign_key "bookings", "properties"
  add_foreign_key "bookings", "users", column: "cleaner_id"
  add_foreign_key "properties", "users"
  add_foreign_key "reviews", "bookings"
  add_foreign_key "tasks", "bookings", on_delete: :cascade
end
