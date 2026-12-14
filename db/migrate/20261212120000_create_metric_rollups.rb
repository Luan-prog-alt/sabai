# Contagens agregadas por intervalo de 5 minutos: requisições, jobs e respostas do assistente.
# Só nomes de código (controller#action, classe do job, desfecho). Nenhum dado de usuário.
class CreateMetricRollups < ActiveRecord::Migration[8.1]
  def change
    create_table :metric_rollups do |t|
      t.datetime :bucket_at, null: false
      t.string :kind, null: false
      t.string :name, null: false
      t.string :dimension, null: false, default: ""
      t.integer :count, null: false, default: 0
      t.bigint :sum_ms, null: false, default: 0
      t.integer :max_ms, null: false, default: 0
      t.integer :slow_count, null: false, default: 0
    end
    add_index :metric_rollups, %i[bucket_at kind name dimension], unique: true,
                                                                 name: "index_metric_rollups_on_bucket_and_key"
  end
end
