class BookingPolicy < ApplicationPolicy
  def index?
    user.admin? || user.host? || user.cleaner?
  end

  def show?
    user.admin? || owned_by_user?
  end

  def precise_location?
    owner_host? || (assigned_cleaner? && (record.accepted? || record.in_progress? || record.completed?))
  end

  def create?
    user.host?
  end

  def cancel?
    return assigned_cleaner? && record.accepted? if user.cleaner?

    user.host? && owned_by_user? && (record.pending? || record.accepted?)
  end

  def accept?
    assigned_cleaner? && record.pending?
  end

  def decline?
    assigned_cleaner? && record.pending?
  end

  def start?
    assigned_cleaner? && record.accepted?
  end

  def decide_start?
    user.host? && record.property.user_id == user.id
  end

  def review?
    user.host? && owned_by_user? && record.completed?
  end

  def complete?
    assigned_cleaner? && record.in_progress?
  end

  def complete_task?
    assigned_cleaner? && record.in_progress?
  end

  # O admin lê a conversa, mas nunca escreve em nome de host ou cleaner.
  # Conversa arquivada é regra do model: quem participa recebe o aviso certo, não um "não autorizado".
  def send_message?
    owned_by_user?
  end

  class Scope < Scope
    def resolve
      if user.admin?
        scope.all
      elsif user.host?
        scope.joins(:property).where(properties: { user_id: user.id })
      elsif user.cleaner?
        scope.where(cleaner_id: user.id)
      else
        scope.none
      end
    end
  end

  private

  def owned_by_user?
    owner_host? || assigned_cleaner?
  end

  def owner_host?
    user.host? && record.property.user_id == user.id
  end

  def assigned_cleaner?
    user.cleaner? && record.cleaner_id == user.id
  end
end
