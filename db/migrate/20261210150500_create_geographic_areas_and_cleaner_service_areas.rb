class CreateGeographicAreasAndCleanerServiceAreas < ActiveRecord::Migration[8.1]
  def change
    create_geographic_areas
    add_index :geographic_areas, %i[country_code normalized_state normalized_city normalized_neighborhood],
              unique: true, name: "index_geographic_areas_on_identity"
    add_reference :properties, :geographic_area, foreign_key: true
    create_cleaner_service_areas
  end

  private

  def create_geographic_areas
    create_table :geographic_areas do |t|
      t.string :country_code, limit: 2, null: false
      t.string :state, null: false
      t.string :city, null: false
      t.string :neighborhood, null: false
      t.string :normalized_state, null: false
      t.string :normalized_city, null: false
      t.string :normalized_neighborhood, null: false
      t.timestamps
    end
  end

  def create_cleaner_service_areas
    create_table :cleaner_service_areas do |t|
      t.references :cleaner, null: false, foreign_key: { to_table: :users }, index: false
      t.references :geographic_area, null: false, foreign_key: true
      t.boolean :primary, null: false, default: false
      t.timestamps

      t.index %i[cleaner_id geographic_area_id], unique: true
      t.index :cleaner_id, unique: true, where: '"primary"', name: "index_cleaner_service_areas_on_primary_cleaner"
    end
  end
end
