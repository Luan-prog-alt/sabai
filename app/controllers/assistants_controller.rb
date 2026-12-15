# Assistente de ajuda: responde com a ajuda do perfil de quem está logado e sugere abrir um ticket.
# A pergunta chega por POST, para não ficar na URL nem no log do roteador.
class AssistantsController < ApplicationController
  before_action :authorize_assistant
  rate_limit to: 5, within: 1.minute, only: :create, by: -> { current_user.id }, with: -> { slow_down }

  def show
  end

  def create
    no_store
    @conversation_token = conversation_token
    conversation = AssistantConversation.new(session, identity: helpers.workspace_assistant_id(current_user),
                                                      surface: request.format.turbo_stream? ? "floating" : "standalone",
                                                      token: @conversation_token)
    @question = AssistantQuestion.new(current_user, question_param, locale: helpers.assistant_briefing_locale,
                                                                    context: conversation.current)
    status = @question.valid? ? :ok : :unprocessable_entity
    conversation.record(@question) if @question.valid?
    return render :create, status: status if request.format.turbo_stream?

    render :show, formats: :html, status: status
  end

  private

  def authorize_assistant
    authorize :assistant, :show?
  end

  def question_param
    form = params[:assistant]
    form[:question] if form.is_a?(ActionController::Parameters)
  end

  def conversation_token
    form = params[:assistant]
    token = form[:conversation_token] if form.is_a?(ActionController::Parameters)
    token if token.is_a?(String) && AssistantConversation::TOKEN.match?(token)
  end

  def slow_down
    locale = AssistantLanguage.detect(question_param, fallback: helpers.assistant_briefing_locale)
    @notice = I18n.t("sabai_chat.slow_assistant", locale: locale)
    if request.format.turbo_stream?
      no_store
      render :create, status: :too_many_requests
    else
      redirect_to assistant_path, alert: @notice, status: :see_other
    end
  end
end
