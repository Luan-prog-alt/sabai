class AddStructuredAddressToProperties < ActiveRecord::Migration[8.1]
  def change
    change_table :properties, bulk: true do |t|
      t.string :country_code
      t.string :postal_code
      t.string :state
      t.string :city
      t.string :street
      t.string :street_number
      t.string :address_complement
    end
  end
end
