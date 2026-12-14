# A saúde da plataforma é só do admin.
class ObservabilityPolicy < ApplicationPolicy
  def show?
    user.admin?
  end
end
