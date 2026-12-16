# Chat público da landing, para quem ainda não tem conta. Página sem login por decisão do time:
# só responde com o texto público do Sabai e não tem caminho até dado de conta (ver VisitorQuestion).
# A pergunta chega por POST, para não ficar na URL nem no log do roteador.
class VisitorChatsController < ApplicationController
  skip_before_action :authenticate_user!
  before_action :send_members_home
  before_action :load_chat
  # Freios por IP, um de rajada e um por hora. O IP serve só de chave do contador, na memória de cada
  # processo e pelo tempo da janela: o app não o grava em banco nem na observabilidade (ele aparece,
  # como em qualquer página, no log de requisição da plataforma). Quem limita o custo de verdade é o VisitorBudget.
  RATE_STORE = ActiveSupport::Cache::MemoryStore.new
  rate_limit to: 6, within: 1.minute, only: :create, store: RATE_STORE, name: "burst",
             by: -> { request.remote_ip }, with: -> { slow_down }
  rate_limit to: 20, within: 1.hour, only: :create, store: RATE_STORE, name: "hourly",
             by: -> { request.remote_ip }, with: -> { slow_down }
  rate_limit to: 30, within: 1.minute, only: :map, store: RATE_STORE, name: "map",
             by: -> { request.remote_ip }, with: -> { head :too_many_requests }

  def show
  end

  def create
    no_store
    @question = VisitorQuestion.new(question_param, locale: helpers.assistant_briefing_locale) unless @chat.finished?
    @chat.record(@question.result.audience) if @question&.valid?
    respond_to do |format|
      format.turbo_stream
      format.html { render :show, status: @question.nil? || @question.valid? ? :ok : :unprocessable_entity }
    end
  end

  # Os pins do mapa da landing: contagens por célula de ~1 km, do tipo que a conversa indicou.
  # O perfil vem da sessão do chat, não da URL. A posição do visitante nunca chega ao Sabai: é o
  # navegador que centraliza o mapa.
  def map
    no_store
    render json: MapPins.public_overview(@chat.audience)
  end

  private

  # Quem tem conta usa o assistente do próprio workspace.
  def send_members_home
    return unless user_signed_in?
    return head(:forbidden) if action_name == "map"

    redirect_to role_home_path(current_user), status: :see_other
  end

  def load_chat
    @chat = VisitorChatSession.new(session)
  end

  def question_param
    form = params[:visitor_chat]
    form[:question] if form.is_a?(ActionController::Parameters)
  end

  # Sem redirecionar: o visitante fica onde está e a conversa continua na tela.
  def slow_down
    locale = AssistantLanguage.detect(question_param, fallback: helpers.assistant_briefing_locale)
    @notice = I18n.t("sabai_chat.slow_visitor", locale: locale)
    respond_to do |format|
      format.turbo_stream { render :create, status: :too_many_requests }
      format.html { render :show, status: :too_many_requests }
    end
  end
end
