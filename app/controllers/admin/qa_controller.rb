module Admin
  # Painel de teste e QA: retrato da plataforma, teste como host, cleaner ou visitante,
  # busca de falhas, mapa de calor e visitas por página.
  class QaController < BaseController
    DEMO_EMAILS = %w[alex.host@sabai.test maria.cleaner@sabai.test].freeze

    def show
      authorize :observability, :show?
      no_store
      @traffic = Observability::TrafficReport.new(params[:window], params[:measure])
      @platform = Observability::PlatformSnapshot.new
      @impersonations = Impersonation.includes(:admin, :user).recent_first.limit(10)
      @demo_accounts = User.where(email: DEMO_EMAILS).where.not(role: :admin).order(:role)
    end
  end
end
