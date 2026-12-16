# Perfil do host: contato, endereço e documentos. Os números dos documentos são gravados criptografados
# (encrypts no model), por isso as colunas são text: o valor cifrado é maior que o número original.
class AddHostProfileFieldsToUsers < ActiveRecord::Migration[8.1]
  def change
    change_table :users, bulk: true do |t|
      t.string :phone
      t.string :address
      t.string :postal_code
      t.text :rg_number
      t.text :cpf_number
      t.text :passport_number
    end
  end
end
