class UserPolicy < ApplicationPolicy
  def update_profile?
    user.cleaner? && record.id == user.id
  end

  def update_plan?
    user.cleaner? && record.id == user.id
  end

  # Painel de hosts do admin: só leitura.
  def admin_index?
    user.admin?
  end

  class Scope < Scope
    def resolve
      user.admin? ? scope.all : scope.none
    end
  end
end
