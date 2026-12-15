module Cleaner
  # Plano de repasse do cleaner. Só muda o que a tela mostra: nada é cobrado.
  class PlansController < ApplicationController
    before_action :require_cleaner

    def edit
      authorize current_user, :update_plan?
    end

    def update
      authorize current_user, :update_plan?

      if current_user.update(params.require(:user).permit(:payout_plan))
        redirect_to edit_cleaner_plan_path, notice: t("cleaner.plans.updated_flash")
      else
        render :edit, status: :unprocessable_entity
      end
    end

    private

    def require_cleaner
      require_role!(:cleaner)
    end
  end
end
