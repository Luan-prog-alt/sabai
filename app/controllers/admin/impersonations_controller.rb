module Admin
  # O admin entra na conta de um host ou cleaner para testar a plataforma como essa pessoa.
  class ImpersonationsController < BaseController
    def create
      target = User.find_by(email: params[:impersonation].try(:fetch, :email, nil).to_s.strip.downcase)
      return unknown_account if target.nil?

      record = Impersonation.new(admin: current_user, user: target, started_at: Time.current)
      authorize record
      record.save!
      admin_salt = current_user.authenticatable_salt
      reset_session
      bypass_sign_in(target)
      session[IMPERSONATION_KEY] = record.id
      session[IMPERSONATOR_KEY] = admin_salt
      redirect_to role_home_path(target), status: :see_other
    end

    private

    # Não há conta para autorizar: quem chega aqui já passou pelo filtro de admin do BaseController.
    def unknown_account
      skip_authorization
      redirect_to admin_qa_path, alert: "No host or cleaner account has this email."
    end
  end
end
