class AddPayoutPlanToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :payout_plan, :string, null: false, default: "standard"
  end
end
