class AvailabilityPolicy < ApplicationPolicy
  def manage?
    user.cleaner?
  end
end
