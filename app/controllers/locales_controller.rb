class LocalesController < ApplicationController
  skip_before_action :authenticate_user!, only: :update

  def update
    selected = normalize_locale(params[:locale])
    persist_locale(selected) if selected

    redirect_to safe_return_path, status: :see_other, allow_other_host: false
  end

  private

  def persist_locale(locale)
    cookies[LOCALE_COOKIE] = {
      value: locale.to_s,
      expires: 1.year.from_now,
      httponly: true,
      same_site: :lax,
      secure: Rails.env.production?
    }
  end

  def safe_return_path
    candidate = safe_internal_path(params[:return_to]) || safe_referer_path
    return candidate if candidate.present? && !candidate.start_with?(locale_path)

    user_signed_in? ? role_home_path(current_user) : root_path
  end

  def safe_internal_path(raw)
    return unless raw.is_a?(String) && raw.start_with?("/") && !raw.start_with?("//", "/\\")

    uri = URI.parse(raw)
    return if uri.scheme.present? || uri.host.present? || uri.path.blank?

    uri.query.present? ? "#{uri.path}?#{uri.query}" : uri.path
  rescue URI::InvalidURIError
    nil
  end

  def safe_referer_path
    return if request.referer.blank?

    uri = URI.parse(request.referer)
    return unless %w[http https].include?(uri.scheme) && uri.host == request.host

    safe_internal_path(uri.request_uri)
  rescue URI::InvalidURIError
    nil
  end
end
