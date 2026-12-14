# Erros agrupados por classe e lugar do código. A mensagem do erro não é guardada:
# ela pode trazer o que a pessoa digitou.
class CreateErrorGroups < ActiveRecord::Migration[8.1]
  def change
    create_table :error_groups do |t|
      t.string :fingerprint, null: false
      t.string :error_class, null: false
      t.string :source, null: false, default: ""
      t.string :location, null: false, default: ""
      t.boolean :handled, null: false, default: false
      t.integer :occurrences, null: false, default: 0
      t.datetime :first_seen_at, null: false
      t.datetime :last_seen_at, null: false
    end
    add_index :error_groups, :fingerprint, unique: true
    add_index :error_groups, :last_seen_at
  end
end
