class CreateBookingMessages < ActiveRecord::Migration[8.1]
  def change
    create_table :booking_messages do |t|
      t.references :booking, null: false, foreign_key: true, index: false
      t.references :sender, null: false, foreign_key: { to_table: :users }
      t.text :body, null: false

      t.timestamps
      t.index %i[booking_id created_at]
    end
  end
end
