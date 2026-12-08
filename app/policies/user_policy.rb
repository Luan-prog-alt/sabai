class UserPolicy < ApplicationPolicy
  def update_profile?
    user.cleaner? && record.id == user.id
  end
end
