class AddAreaCoordinateSource < ActiveRecord::Migration[8.1]
  def change
    add_column :properties, :area_coordinate_source, :string
    add_column :users, :area_coordinate_source, :string
  end
end
