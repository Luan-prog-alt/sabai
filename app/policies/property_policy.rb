class PropertyPolicy < ApplicationPolicy
  def index?
    user.host?
  end

  def show?
    user.host? && record.user_id == user.id
  end

  def create?
    user.host?
  end

  def update?
    user.host? && record.user_id == user.id
  end

  def destroy?
    user.host? && record.user_id == user.id
  end

  class Scope < Scope
    def resolve
      user.host? ? scope.where(user_id: user.id) : scope.none
    end
  end
end
