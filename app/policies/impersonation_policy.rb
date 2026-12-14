# Entrar na conta de outra pessoa: só o admin começa, nunca na conta de outro admin.
# Quem encerra é a própria sessão que está usando a conta.
class ImpersonationPolicy < ApplicationPolicy
  def create?
    user.admin? && record.admin == user && !record.user.admin?
  end

  def destroy?
    record.user == user && record.ended_at.nil?
  end
end
