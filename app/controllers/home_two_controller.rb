# A home-2: uma landing paralela, sem login, com o chat e o mapa públicos em JSON para a página desenhar.
# Segue as regras do chat da landing (VisitorChatsController): só texto público, nada do visitante gravado,
# mapa só com contagens por área da população fictícia. Difere em três pontos: limite de 10 mensagens em
# contador próprio, filtro de caracteres e a ajuda de host e cleaner junto do texto público (RAG).
class HomeTwoController < ApplicationController
  CHAT_KEY = "home_two_chat".freeze
  CHAT_LIMIT = 10

  skip_before_action :authenticate_user!
  before_action :send_members_home
  before_action :load_chat, except: :show
  # Os mesmos freios por IP do chat da landing, em contadores próprios. O IP é só a chave do contador,
  # na memória do processo: não vai a banco nem à observabilidade. O custo é limitado pelo VisitorBudget.
  RATE_STORE = ActiveSupport::Cache::MemoryStore.new
  rate_limit to: 6, within: 1.minute, only: :chat, store: RATE_STORE, name: "burst",
             by: -> { request.remote_ip }, with: -> { slow_down }
  rate_limit to: 20, within: 1.hour, only: :chat, store: RATE_STORE, name: "hourly",
             by: -> { request.remote_ip }, with: -> { slow_down }
  rate_limit to: 30, within: 1.minute, only: :map, store: RATE_STORE, name: "map",
             by: -> { request.remote_ip }, with: -> { head :too_many_requests }

  def show
    @chat = VisitorChatSession.new(session, key: CHAT_KEY, limit: CHAT_LIMIT)
    @map_token = MapboxGeocoder.public_token
    render layout: false
  end

  def chat
    no_store
    return render json: state(:finished) if @chat.finished?

    question = VisitorQuestion.new(question_param, surface: :home_two)
    return render json: state(:invalid), status: :unprocessable_entity unless question.valid?
    return render json: state(:characters), status: :unprocessable_entity unless question.allowed_characters?

    result = question.result
    @chat.record(result.audience)
    render json: state(result.outcome).merge(reply_fields(result))
  end

  # As mesmas contagens por célula de ~1 km do mapa da landing, dos dois tipos. O perfil que a conversa
  # indicou vem da sessão e só escolhe, na página, que tipo aparece primeiro.
  def map
    no_store
    render json: MapPins.public_overview.merge(audience: @chat.audience)
  end

  private

  def send_members_home
    return unless user_signed_in?
    return head(:forbidden) unless action_name == "show"

    redirect_to role_home_path(current_user), status: :see_other
  end

  def load_chat
    @chat = VisitorChatSession.new(session, key: CHAT_KEY, limit: CHAT_LIMIT)
  end

  def question_param
    form = params[:visitor_chat]
    form[:question] if form.is_a?(ActionController::Parameters)
  end

  # O que a página precisa para desenhar a conversa. Texto puro: a página escreve com textContent.
  def state(status)
    { status: status, remaining: @chat.remaining, limit: @chat.limit, finished: @chat.finished?,
      audience: @chat.audience }
  end

  def reply_fields(result)
    entry = result.entry
    { reply: result.reply, guard: result.guard_reason&.to_s,
      entry: entry && { question: entry.question, answer: entry.answer } }
  end

  def slow_down
    render json: state(:slow_down), status: :too_many_requests
  end
end
