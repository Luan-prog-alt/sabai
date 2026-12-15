module Admin
  class CleanersController < BaseController
    STATS = "users.*, cleaner_ratings.average AS rating_average, COALESCE(cleaner_ratings.total, 0) AS rating_total, " \
            "(SELECT COUNT(*) FROM bookings WHERE bookings.cleaner_id = users.id " \
            "AND bookings.status = 'completed') AS completed_count".freeze

    def index
      authorize User, :index?
      @cleaners = policy_scope(User).cleaners.best_rated_first.select(STATS)
    end

    def update
      cleaner = policy_scope(User).cleaners.find(params[:id])
      authorize cleaner
      cleaner.update!(active: params.expect(user: [:active])[:active])
      state = cleaner.active? ? "activated" : "deactivated"
      redirect_to admin_cleaners_path, notice: "#{cleaner.name.presence || cleaner.email} #{state}.", status: :see_other
    end
  end
end
