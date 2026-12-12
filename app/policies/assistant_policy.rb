# O assistente de ajuda é do workspace de host e de cleaner. O admin responde pelos tickets.
class AssistantPolicy < ApplicationPolicy
  def show?
    user.host? || user.cleaner?
  end
end
