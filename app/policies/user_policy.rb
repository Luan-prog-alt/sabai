class UserPolicy < ApplicationPolicy
  def view_cleaner_profile?
    user.host? && record.active? && record.cleaner_profile_complete?
  end

  def update_profile?
    user.cleaner? && record.id == user.id
  end

  # Perfil do host com documentos: só o próprio host. O admin vê pelo "entrar como", sob esta mesma regra.
  def update_host_profile?
    user.host? && record.id == user.id
  end

  def update_plan?
    user.cleaner? && record.id == user.id
  end

  # Painel de cleaners do admin: listar e ativar ou desativar, nada além disso.
  def index?
    user.admin?
  end

  def update?
    user.admin? && record.cleaner?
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
