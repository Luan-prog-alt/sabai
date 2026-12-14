# A volta: encerra o uso da conta e devolve a sessão ao admin que entrou nela.
class ImpersonationsController < ApplicationController
  def destroy
    authorize impersonation || Impersonation.new, :destroy?
    if leave_impersonation
      redirect_to admin_qa_path, notice: "You are back in your admin account.", status: :see_other
    else
      redirect_to new_user_session_path, alert: "Sign in again to return to the admin.", status: :see_other
    end
  end
end
