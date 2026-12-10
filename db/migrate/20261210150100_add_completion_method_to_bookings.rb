class AddCompletionMethodToBookings < ActiveRecord::Migration[8.1]
  def change
    add_column :bookings, :completion_method, :string
    add_check_constraint :bookings, "completion_method IN ('manual', 'automatic')",
                         name: "bookings_completion_method"
    add_index :bookings, :ends_at, where: "status IN ('accepted', 'in_progress')",
              name: "index_bookings_on_confirmed_ends_at"
  end
end
