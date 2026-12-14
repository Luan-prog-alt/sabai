module Admin
  # Saúde da plataforma: requisições, erros, jobs e assistente, só em números agregados.
  class ObservabilityController < BaseController
    def show
      authorize :observability, :show?
      no_store
      @report = Observability::HealthReport.new(params[:window])
    end
  end
end
