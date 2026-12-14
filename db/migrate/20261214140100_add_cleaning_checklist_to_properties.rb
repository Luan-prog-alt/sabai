# Checklist de limpeza de cada imóvel, um item por linha. Vazio, vale a lista padrão do booking.
class AddCleaningChecklistToProperties < ActiveRecord::Migration[8.1]
  def change
    add_column :properties, :cleaning_checklist, :text
  end
end
