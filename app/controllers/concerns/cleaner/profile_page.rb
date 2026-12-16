module Cleaner
  module ProfilePage
    private

    def load_profile_reviews
      @reviews = @user.reviews.includes(booking: { property: :user }).order(created_at: :desc, id: :desc).load
      @average_rating = @user.average_rating if @reviews.any?
    end

    def load_profile_availability(user = @user)
      @availability_values = user.availabilities.index_by(&:wday)
    end
  end
end
