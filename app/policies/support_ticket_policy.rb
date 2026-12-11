class SupportTicketPolicy < ApplicationPolicy
  def index?
    user.admin? || user.host? || user.cleaner?
  end

  def show?
    user.admin? || owner?
  end

  def create?
    user.host? || user.cleaner?
  end

  def reply?
    show?
  end

  def close?
    show?
  end

  class Scope < Scope
    def resolve
      if user.admin?
        scope.all
      elsif user.host? || user.cleaner?
        scope.where(user_id: user.id)
      else
        scope.none
      end
    end
  end

  private

  def owner?
    (user.host? || user.cleaner?) && record.user_id == user.id
  end
end
