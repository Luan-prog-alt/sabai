class JobPostPolicy < ApplicationPolicy
  def index?
    user.host? || user.cleaner?
  end

  def show?
    owner? || visible_to_cleaner?
  end

  def new?
    user.host?
  end

  # Sem imóvel, quem responde é a validação do model, com a mensagem certa.
  def create?
    user.host? && (record.property.nil? || owner?)
  end

  def cancel?
    owner?
  end

  def pay?
    owner? && record.awaiting_payment?
  end

  def hire?
    owner?
  end

  # Cleaner desativado pelo admin não recebe pedidos: também não se candidata.
  def apply?
    user.cleaner? && user.active? && record.accepting_applications?
  end

  def withdraw?
    user.cleaner?
  end

  class Scope < Scope
    def resolve
      if user.admin?
        scope.all
      elsif user.host?
        scope.owned_by(user)
      elsif user.cleaner?
        scope.open.upcoming.or(scope.applied_by(user))
      else
        scope.none
      end
    end
  end

  private

  def owner?
    user.host? && record.property&.user_id == user.id
  end

  def visible_to_cleaner?
    return false unless user.cleaner?

    record.accepting_applications? || record.job_applications.exists?(cleaner_id: user.id)
  end
end
