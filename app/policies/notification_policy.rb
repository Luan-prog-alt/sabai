# Central de notificações do workspace de host e cleaner.
# Admin sem impersonation não acessa; durante QA impersonation vale a conta efetiva da sessão.
class NotificationPolicy < ApplicationPolicy
  def index?
    workspace_user?
  end

  def read?
    workspace_user? && record.recipient_id == user.id
  end

  def read_all?
    workspace_user?
  end

  class Scope < Scope
    def resolve
      if user.host? || user.cleaner?
        scope.where(recipient_id: user.id)
      else
        scope.none
      end
    end
  end

  private

  def workspace_user?
    user.host? || user.cleaner?
  end
end
