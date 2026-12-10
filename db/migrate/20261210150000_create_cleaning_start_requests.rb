class CreateCleaningStartRequests < ActiveRecord::Migration[8.1]
  def change
    create_table :cleaning_start_requests do |t|
      t.references :booking, null: false, foreign_key: true
      t.string :status, null: false, default: "pending"
      t.datetime :requested_at, null: false
      t.datetime :resolved_at
      t.timestamps

      t.index :booking_id, unique: true, where: "status = 'pending'",
              name: "index_cleaning_start_requests_on_pending_booking"
      t.check_constraint "status IN ('pending', 'approved', 'declined', 'expired')",
                         name: "cleaning_start_requests_status"
    end
  end
end
