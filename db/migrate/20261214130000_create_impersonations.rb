# Rastro de cada vez que um admin entra na conta de um host ou cleaner pelo painel de QA.
# Se a conta for excluída, a linha fica, sem a referência: excluir a conta nunca é barrado pelo rastro.
class CreateImpersonations < ActiveRecord::Migration[8.1]
  def change
    create_table :impersonations do |t|
      t.references :admin, foreign_key: { to_table: :users, on_delete: :nullify }
      t.references :user, foreign_key: { on_delete: :nullify }
      t.datetime :started_at, null: false
      t.datetime :ended_at
    end
    add_index :impersonations, :started_at
  end
end
