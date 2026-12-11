# A busca é do workspace de host e de cleaner. O admin tem as listas do console.
class SearchPolicy < ApplicationPolicy
  def show?
    user.host? || user.cleaner?
  end
end
