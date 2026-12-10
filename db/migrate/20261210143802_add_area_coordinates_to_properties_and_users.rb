# Ponto aproximado do bairro (nunca do endereço), usado só para calcular distância.
class AddAreaCoordinatesToPropertiesAndUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :properties, :area_latitude, :float
    add_column :properties, :area_longitude, :float
    add_column :users, :area_latitude, :float
    add_column :users, :area_longitude, :float
  end
end
