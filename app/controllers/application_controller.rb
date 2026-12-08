class ApplicationController < ActionController::Base
  include Pundit::Authorization

  rescue_from Pundit::NotAuthorizedError, with: :user_not_authorized

  before_action :authenticate_user!

  after_action :verify_authorized, unless: -> { skip_pundit? || action_name == "index" }
  after_action :verify_policy_scoped, if: -> { action_name == "index" && !skip_pundit? }

  private

  def skip_pundit?
    devise_controller? || controller_name == "pages"
  end

  def require_role!(role)
    return if current_user.public_send("#{role}?")

    redirect_to root_path, alert: "You are not authorized to access this page."
  end

  def user_not_authorized
    redirect_to root_path, alert: "You are not authorized to perform this action."
  end
end
