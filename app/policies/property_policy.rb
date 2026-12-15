class PropertyPolicy < ApplicationPolicy
  def index?
    user.host?
  end

  # Painel de imóveis do admin: só leitura.
  def admin_index?
    user.admin?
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
      if user.admin?
        scope.all
      elsif user.host?
        scope.where(user_id: user.id)
      else
        scope.none
      end
    end
  end
end
