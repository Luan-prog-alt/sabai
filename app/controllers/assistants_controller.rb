# Assistente de ajuda: responde com a ajuda do perfil de quem está logado e sugere abrir um ticket.
# A pergunta chega por POST, para não ficar na URL nem no log do roteador.
class AssistantsController < ApplicationController
  before_action :authorize_assistant
  rate_limit to: 5, within: 1.minute, only: :create, by: -> { current_user.id }, with: -> { slow_down }

  def show
    return unless current_user.host? && request.headers["X-Sec-Purpose"] != "prefetch"

    no_store
    @conversation_token = SecureRandom.hex(12)
    prepare_proactive_replacement(assistant_conversation)
  end

  def create
    no_store
    @conversation_token = conversation_token
    conversation = assistant_conversation
    return replacement_decision(conversation) if assistant_form.key?(:decision)
    return proactive_replacement(conversation) if assistant_form[:proactive] == "1"

    @question = AssistantQuestion.new(current_user, question_param, locale: helpers.assistant_briefing_locale,
                                                                    context: conversation.current)
    status = @question.valid? ? :ok : :unprocessable_entity
    conversation.record(@question) if @question.valid?
    return render :create, status: status if floating_request?

    render :show, formats: :html, status: status
  end

  private

  def floating_request?
    request.format.turbo_stream? && turbo_frame_request_id != "assistant-conversation"
  end

  def assistant_conversation
    AssistantConversation.new(session, identity: helpers.workspace_assistant_id(current_user),
                                       surface: floating_request? ? "floating" : "standalone",
                                       token: @conversation_token)
  end

  def proactive_replacement(conversation)
    return head :no_content unless floating_request?

    if (token = assistant_form[:timed_cancellation].presence)
      return head :unprocessable_entity unless token.is_a?(String)

      DemoCalendarDataset::TimedCancellation.cancel!(current_user, token)
      @timed_notification = AssistantBriefing.new(current_user, locale: helpers.assistant_briefing_locale)
      return render :create
    end
    prepare_proactive_replacement(conversation)
    @proactive_cards.present? ? render(:create) : render(turbo_stream: [])
  rescue DemoCalendarDataset::TimedCancellation::Invalid, Booking::InvalidTransition, ActiveRecord::RecordNotFound
    head :unprocessable_entity
  end

  def prepare_proactive_replacement(conversation)
    return unless current_user.host? && @conversation_token

    offered_at = conversation.current&.dig("replacement_offer", "at")
    return if offered_at && offered_at >= AssistantReplacement::TTL.ago.to_i

    @proactive_locale = helpers.assistant_briefing_locale
    briefing = AssistantBriefing.new(current_user, locale: @proactive_locale)
    @proactive_cards = []
    briefing.replacement_targets(excluding: conversation.seen_replacements).first(AssistantDesk::LIMIT).each do |target|
      prepared = conversation.prepared_replacement(target.cancellation.id)
      card = briefing.replacement_card(target, prepared: prepared)
      @proactive_cards << card
      conversation.present_replacement(target.cancellation.id, card.offer, locale: @proactive_locale)
      break if card.offer
    end
  end

  def replacement_decision(conversation)
    decision = assistant_form[:decision]
    locale = { "en" => :en, "pt-BR" => :'pt-BR' }.fetch(conversation.current&.fetch("locale", nil),
                                                        helpers.assistant_briefing_locale)
    key = replacement_result(conversation, decision)
    @replacement_receipt = I18n.t("sabai_chat.desk.#{key}", locale: locale)
    prepare_proactive_replacement(conversation) if @advance_proactive
    return render :create if floating_request?

    render :show, formats: :html
  end

  def replacement_result(conversation, decision)
    return :replacement_stale unless current_user.host? && %w[yes no].include?(decision)

    offer = conversation.take_replacement_offer(assistant_form[:offer_nonce])
    return :replacement_stale unless offer

    @decided_offer_nonce = offer.fetch("nonce")
    @advance_proactive = offer["proactive"]
    return :replacement_skipped if decision == "no"

    AssistantReplacement.new(current_user).confirm!(offer)
    :replacement_sent
  rescue AssistantReplacement::Stale, ActiveRecord::RecordInvalid, ActiveRecord::RecordNotFound,
         ActiveRecord::Deadlocked, ActiveRecord::LockWaitTimeout, Pundit::NotAuthorizedError
    :replacement_stale
  end

  def assistant_form
    form = params[:assistant]
    form.is_a?(ActionController::Parameters) ? form : {}
  end

  def authorize_assistant
    authorize :assistant, :show?
  end

  def question_param
    assistant_form[:question]
  end

  def conversation_token
    token = assistant_form[:conversation_token]
    token if token.is_a?(String) && AssistantConversation::TOKEN.match?(token)
  end

  def slow_down
    locale = AssistantLanguage.detect(question_param, fallback: helpers.assistant_briefing_locale)
    @notice = I18n.t("sabai_chat.slow_assistant", locale: locale)
    if floating_request?
      no_store
      render :create, status: :too_many_requests
    else
      redirect_to assistant_path, alert: @notice, status: :see_other
    end
  end
end
