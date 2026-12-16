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

    question = VisitorQuestion.new(question_param, surface: :home_two, locale: helpers.assistant_briefing_locale)
    return invalid_question(:invalid, question.locale, count: VisitorQuestion::MIN_LENGTH) unless question.valid?
    return invalid_question(:characters, question.locale) unless question.allowed_characters?

    result = question.result
    @chat.record(result.audience)
    render json: state(result.outcome).merge(reply_fields(result, question.locale))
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

  def invalid_question(reason, locale, **values)
    notice = I18n.t("sabai_chat.#{reason}", locale: locale, **values)
    render json: state(reason).merge(notice: notice), status: :unprocessable_entity
  end

  def reply_fields(result, locale)
    entry = result.entry
    notice = reply_notice(result, locale)
    reply = result.reply
    if reply
      signup = "#{I18n.t("sabai_chat.sign_up_#{result.audience}", locale: locale)}." if result.audience
      reply = [reply, notice, signup].compact.join(" ")
      notice = nil
    end
    { reply: reply, guard: result.guard_reason&.to_s, notice: notice,
      entry: entry && { question: entry.question_for(locale), answer: entry.answer_for(locale) } }
  end

  def reply_notice(result, locale)
    key = case result.outcome
          when :answered, :social then (:partial if result.partial)
          when :blocked then result.guard_reason == :injection ? :outside : :blocked
          when :outside then :outside
          else :no_match
          end
    I18n.t("sabai_chat.#{key}", locale: locale) if key
  end

  def slow_down
    locale = AssistantLanguage.detect(question_param, fallback: helpers.assistant_briefing_locale)
    notice = I18n.t("sabai_chat.slow_visitor", locale: locale)
    render json: state(:slow_down).merge(notice: notice), status: :too_many_requests
  end
end
