class CreateSupportTickets < ActiveRecord::Migration[8.1]
  def change
    create_table :support_tickets do |t|
      t.references :user, null: false, foreign_key: true
      t.references :booking, foreign_key: { on_delete: :nullify }
      t.string :category, null: false
      t.string :subject, null: false
      t.string :status, null: false, default: "open"

      t.timestamps
      t.index %i[status updated_at]
    end

    create_table :support_ticket_messages do |t|
      t.references :support_ticket, null: false, foreign_key: true
      t.references :author, null: false, foreign_key: { to_table: :users }
      t.text :body, null: false

      t.timestamps
    end
  end
end
