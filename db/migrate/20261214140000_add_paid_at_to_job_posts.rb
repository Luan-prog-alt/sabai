# Checkout simulado da vaga: quando o host confirmou o pagamento e a vaga foi ao mural.
class AddPaidAtToJobPosts < ActiveRecord::Migration[8.1]
  def change
    add_column :job_posts, :paid_at, :datetime
  end
end
