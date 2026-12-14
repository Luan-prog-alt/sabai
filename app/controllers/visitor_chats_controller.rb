# Chat público da landing, para quem ainda não tem conta. Página sem login por decisão do time:
# só responde com o texto público do Sabai e não tem caminho até dado de conta (ver VisitorQuestion).
# A pergunta chega por POST, para não ficar na URL nem no log do roteador.
class VisitorChatsController < ApplicationController
  skip_before_action :authenticate_user!
  before_action :send_members_home
  before_action :load_chat
  # Freios por IP, um de rajada e um por hora. O IP serve só de chave do contador, na memória de cada
  # processo e pelo tempo da janela: não é gravado. Quem limita o custo de verdade é o VisitorBudget.
  RATE_STORE = ActiveSupport::Cache::MemoryStore.new
  rate_limit to: 6, within: 1.minute, only: :create, store: RATE_STORE, name: "burst",
             by: -> { request.remote_ip }, with: -> { slow_down }
  rate_limit to: 20, within: 1.hour, only: :create, store: RATE_STORE, name: "hourly",
             by: -> { request.remote_ip }, with: -> { slow_down }

  def show
  end

  def create
    no_store
    @question = VisitorQuestion.new(question_param) unless @chat.finished?
    @chat.record(@question.result.audience) if @question&.valid?
    respond_to do |format|
      format.turbo_stream
      format.html { render :show, status: @question.nil? || @question.valid? ? :ok : :unprocessable_entity }
    end
  end

  private

  # Quem tem conta usa o assistente do próprio workspace.
  def send_members_home
    redirect_to role_home_path(current_user), status: :see_other if user_signed_in?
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
    @notice = "You are asking too fast. Try again in a little while."
    respond_to do |format|
      format.turbo_stream { render :create, status: :too_many_requests }
      format.html { render :show, status: :too_many_requests }
    end
  end
end
