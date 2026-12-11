class FaqPolicy < ApplicationPolicy
  def show?
    user.host? || user.cleaner?
  end
end
