module Host
  class PostalCodesController < ApplicationController
    before_action :require_host

    STATUSES = {
      invalid: :unprocessable_entity, not_found: :not_found, timeout: :gateway_timeout,
      invalid_response: :bad_gateway, unavailable: :service_unavailable
    }.freeze

    def show
      authorize Property, :create?
      no_store
      result = ViaCep.lookup(params[:cep])
      render json: { status: result.status, address: result.address }, status: STATUSES.fetch(result.status, :ok)
    end

    private

    def require_host
      return if current_user.host?

      request.format.json? ? head(:forbidden) : require_role!(:host)
    end
  end
end
