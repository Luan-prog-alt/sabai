module Host
  # "Sabai recomenda", carregado à parte (turbo frame) para a lista de cleaners não esperar pela IA.
  # Só sugere: o pedido nasce quando o host escolhe o cleaner e envia o formulário de BookingsController.
  class RecommendationsController < ApplicationController
    before_action -> { require_role!(:host) }

    def show
      property = policy_scope(Property).find(params[:property_id])
      authorize Booking.new(property: property), :create?
      no_store
      starts_at, ends_at = params.values_at(:starts_at, :ends_at).map(&:to_s)
      cleaners = User.available_for(starts_at, ends_at).with_complete_cleaner_profile
      return render(layout: false) unless bookable?(starts_at, ends_at)

      @recommendation = CleanerRecommender.recommend(property: property, cleaners: cleaners)
      render layout: false
    end

    private

    # O mesmo limite da busca: começa no futuro, dentro do prazo da agenda, e termina no mesmo dia.
    def bookable?(starts_at, ends_at)
      window = User.booking_window(starts_at, ends_at)
      window.present? && window.first > ScheduleClock.now && window.first <= ScheduleClock.latest
    end
  end
end
