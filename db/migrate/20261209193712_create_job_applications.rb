class CreateJobApplications < ActiveRecord::Migration[8.1]
  def change
    create_table :job_applications do |t|
      t.references :job_post, null: false, foreign_key: { on_delete: :cascade }
      t.references :cleaner, null: false, foreign_key: { to_table: :users, on_delete: :cascade }
      t.integer :proposed_price, null: false
      t.text :message
      t.string :status, null: false, default: "pending"

      t.timestamps
    end

    add_index :job_applications, %i[job_post_id cleaner_id], unique: true
    add_check_constraint :job_applications, "proposed_price > 0", name: "job_applications_proposed_price_positive"
  end
end
