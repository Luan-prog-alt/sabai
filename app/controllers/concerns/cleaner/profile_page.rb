module Cleaner
  module ProfilePage
    private

    def load_profile_page(availability_values: @user.availabilities.index_by(&:wday))
      @reviews = @user.reviews.order(created_at: :desc, id: :desc).load
      @average_rating = @user.average_rating if @reviews.any?
      @availability_values = availability_values
    end
  end
end
