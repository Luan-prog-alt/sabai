class AddVirtualTourUrlToProperties < ActiveRecord::Migration[8.1]
  def change
    add_column :properties, :virtual_tour_url, :string, limit: 2048
  end
end
