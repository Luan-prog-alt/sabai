class ExpandBookingWorkflow < ActiveRecord::Migration[8.1]
  def change
    change_column_default :users, :role, from: nil, to: "host"
    change_column_null :users, :role, false, "host"
    add_user_profile_columns
    create_properties
    add_booking_columns
    create_availabilities
    create_tasks
  end

  private

  def add_user_profile_columns
    add_column :users, :name, :string, null: false, default: ""
    add_column :users, :active, :boolean, null: false, default: true
    add_column :users, :bio, :text
    add_column :users, :neighborhoods, :text
    add_column :users, :price_per_cleaning, :integer, null: false, default: 0
  end

  def create_properties
    create_table :properties do |t|
      t.references :user, null: false, foreign_key: true
      add_property_details(t)
      t.timestamps
    end
  end

  def add_property_details(table)
    table.string :name, null: false
    table.string :address, null: false
    table.string :neighborhood, null: false
    table.integer :bedrooms, null: false, default: 1
    table.integer :bathrooms, null: false, default: 1
    table.text :notes
    table.text :access_instructions
  end

  def add_booking_columns
    add_reference :bookings, :cleaner, null: false, foreign_key: { to_table: :users }
    add_reference :bookings, :property, null: false, foreign_key: true
    add_booking_attributes
    add_booking_schedule_indexes
  end

  def add_booking_attributes
    add_column :bookings, :starts_at, :datetime, null: false
    add_column :bookings, :ends_at, :datetime, null: false
    add_column :bookings, :status, :string, null: false, default: "pending"
    add_column :bookings, :price, :integer, null: false
    add_column :bookings, :note, :text
    add_column :bookings, :started_at, :datetime
    add_column :bookings, :completed_at, :datetime
    add_index :bookings, :status
  end

  def add_booking_schedule_indexes
    add_index :bookings, %i[cleaner_id starts_at ends_at]
    add_index :bookings, %i[property_id starts_at ends_at]
  end

  def create_availabilities
    create_table :availabilities do |t|
      t.references :user, null: false, foreign_key: true
      t.integer :wday, null: false
      t.time :starts_at, null: false
      t.time :ends_at, null: false
      t.timestamps
    end
    add_index :availabilities, %i[user_id wday], unique: true
  end

  def create_tasks
    create_table :tasks do |t|
      t.references :booking, null: false, foreign_key: { on_delete: :cascade }
      t.string :description, null: false
      t.boolean :done, null: false, default: false
      t.datetime :completed_at
      t.timestamps
    end
  end
end
