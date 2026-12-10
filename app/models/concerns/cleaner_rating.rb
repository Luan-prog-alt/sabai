# Nota do cleaner: a média das avaliações que os hosts deixaram nas limpezas dele.
module CleanerRating
  extend ActiveSupport::Concern

  BEST_RATED_ORDER = "cleaner_ratings.average DESC NULLS LAST, cleaner_ratings.total DESC NULLS LAST, " \
                     "users.created_at ASC".freeze

  included do
    has_many :reviews, through: :cleaner_bookings
  end

  class_methods do
    # Mais bem avaliado primeiro. No empate vem quem tem mais avaliações e, depois, a conta mais
    # antiga; quem ainda não foi avaliado fica no fim. Funciona encadeado em qualquer lista de
    # cleaners, inclusive a de elegíveis (User.available_for), e é a ordem do fallback da IA.
    def best_rated_first
      ratings = Review.joins(:booking).group("bookings.cleaner_id")
                      .select("bookings.cleaner_id, AVG(reviews.rating) AS average, COUNT(*) AS total")
      unscoped.where(id: all.select(:id))
              .joins("LEFT JOIN (#{ratings.to_sql}) cleaner_ratings ON cleaner_ratings.cleaner_id = users.id")
              .order(Arel.sql(BEST_RATED_ORDER))
    end
  end

  # Média com uma casa decimal; nil para quem ainda não foi avaliado.
  def average_rating
    reviews.average(:rating)&.to_f&.round(1)
  end
end
