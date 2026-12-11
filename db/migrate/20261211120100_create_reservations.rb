class CreateReservations < ActiveRecord::Migration[8.1]
  def change
    create_table :reservations do |t|
      t.references :property, null: false, foreign_key: true, index: false
      t.datetime :check_in_at, null: false
      t.datetime :check_out_at, null: false
      t.string :source, default: "demo", null: false
      t.string :demo_key

      t.timestamps

      t.index %i[property_id check_in_at]
      t.index %i[property_id demo_key], unique: true
      t.check_constraint "check_out_at > check_in_at", name: "reservations_checkout_after_checkin"
      t.check_constraint "source = 'demo'", name: "reservations_demo_source"
    end
  end
end
