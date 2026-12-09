class CreateJobPosts < ActiveRecord::Migration[8.1]
  def change
    create_table :job_posts do |t|
      t.references :property, null: false, foreign_key: { on_delete: :cascade }
      t.references :booking, foreign_key: { on_delete: :nullify }, index: { unique: true }
      t.datetime :starts_at, null: false
      t.datetime :ends_at, null: false
      t.integer :suggested_price, null: false
      t.text :note
      t.string :status, null: false, default: "open"

      t.timestamps
    end

    add_index :job_posts, %i[status starts_at]
    add_check_constraint :job_posts, "suggested_price > 0", name: "job_posts_suggested_price_positive"
  end
end
