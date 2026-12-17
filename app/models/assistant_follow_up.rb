# Resolves clear references locally. Full questions still go through AssistantRouter.
class AssistantFollowUp
  include AssistantScheduleGapRouting

  Plan = Data.define(:route, :selection)
  TOPICS = %w[cleanings summary pending_requests cleaning_needed turnover_conflicts schedule_conflicts schedule_gaps
              schedule_opportunities replace_cleaning cleaning_expenses earnings request_cleaning cancel_cleaning
              review_cleaning].freeze
  BOOKING_LISTS = %w[cleanings pending_requests].freeze
  MONEY = %w[cleaning_expenses earnings].freeze
  PERIODS = {
    "next_month" => /(?:next month|(?:no |para o )?proximo mes)/,
    "last_month" => /(?:last month|(?:no )?mes passado)/,
    "this_month" => /(?:this month|(?:n?este )mes)/,
    "next_week" => /(?:next week|(?:na |para a )?proxima semana)/,
    "this_week" => /(?:this week|(?:n?esta )semana)/,
    "tomorrow" => /(?:tomorrow|amanha)/,
    "today" => /(?:today|hoje)/
  }.freeze
  CONNECTOR = /\A(?:(?:and )?what about|and|e)\s+/
  SINGULAR = Regexp.union(/\b(?:that (?:one|booking|cleaning)|it)\b/, /\bd?ess[ae] (?:limpeza|reserva|pedido)\b/)
  ORDINALS = {
    /\b(?:the first(?: one)?|a primeira|o primeiro)\b/ => 0,
    /\b(?:the second(?: one)?|a segunda|o segundo)\b/ => 1,
    /\b(?:the third(?: one)?|a terceira|o terceiro)\b/ => 2
  }.freeze
  DETAIL = Regexp.union(
    /\A(?:(?:what time is|which property is|show me|(?:can i )?cancel) )?(?:that (?:one|booking|cleaning)|it)\z/,
    /\A(?:(?:show me|(?:can i )?cancel) )?the (?:first|second|third)(?: one)?\z/,
    /\A(?:(?:que horas e|mostre|cancele|posso cancelar) )?ess[ae](?: (?:limpeza|reserva|pedido|pendencia))?\z/,
    /\Aqual o horario d?ess[ae] (?:limpeza|reserva|pedido)\z/,
    /\A(?:(?:mostre|cancele|posso cancelar) )?[ao] (?:primeir[ao]|segund[ao]|terceir[ao])\z/,
    /\A(?:me fal[ae] sobre )?[ao] (?:primeir[ao]|segund[ao]|terceir[ao]) (?:limpeza|reserva|pedido|pendencia)\z/
  )
  COST_REFERENCE = Regexp.union(
    /\Ahow much (?:will|would|do) (?:those|they|it|that (?:one|booking)) cost\z/,
    /\Ahow much (?:will|would|do) i (?:earn|make|pay) (?:from|for) (?:those|them|it|that one)\z/,
    /\Aquanto[ ](?:vou[ ](?:ganhar|gastar|receber|pagar)|fica|custam?)[ ]
      (?:com[ ]|por[ ])?(?:(?:n|d)?ess[ae]s?|isso)(?:[ ]limpezas?)?\z/x
  )
  FORECAST = Regexp.union(
    /\Ahow much (?:will i (?:earn|pay)|do i expect to (?:earn|pay))\z/,
    /\Aquanto (?:tenho previsto(?: receber)?|vou (?:ganhar|receber|pagar|gastar))\z/
  )
  PENDING = Regexp.union(
    /\Awhich (?:ones|of (?:those|them)) (?:are )?(?:still )?pending\z/,
    /\Aquais(?: del[ae]s)? (?:ainda )?(?:estao |ficaram )?pendentes\z/
  )
  CONFLICTS = Regexp.union(
    /\A(?:do|will) any of (?:them|those) (?:conflict|overlap)\z/,
    /\A(?:(?:alguma|algum)(?: del[ae]s)? (?:tem conflito|conflita)|ha conflitos entre elas)\z/
  )
  PROPERTY_REFERENCE = Regexp.union(
    /\A(?:(?:for )?(?:that|the same) property|there)\z/,
    /\A(?:n?ess[ae] (?:imovel|propriedade)|la)\z/
  )
  BARE_REFERENCE = /\A(?:those|them|these|essas|esses|elas|eles)\z/
  EXPLICIT_REFERENCE = Regexp.union(
    /\b(?:those (?:cleanings|bookings)|that (?:one|property|booking|cleaning))\b/,
    /\b(?:dess[ae]s? (?:limpezas?|reservas?|imoveis?)|dess[ae] imovel|ness[ae] imovel)\b/
  )

  def initialize(user, text, context)
    @user = user
    @text = AssistantLanguage.normalize(text).sub(/[?!.,;]+\z/, "").squish
    @context = valid_context(context)
  end

  def resolve
    phrase = @text.sub(CONNECTOR, "")
    periods = PERIODS.select { |_, pattern| phrase.match?(/\b#{pattern}\b/) }
    return :clarification if periods.size > 1 && CONNECTOR.match?(@text)

    schedule = schedule_question(phrase, periods) if @user.cleaner?
    return schedule if schedule

    period = periods.first
    subject = period ? phrase.sub(/\b#{period.last}\b/, "").strip : phrase
    subject = subject.sub(/(?:\A|\s+)(?:in|for|on|na|no|em|para|o|a)\z/, "")
    timeframe = period&.first

    resolve_subject(subject, timeframe)
  end

  # If a fuller reference needed the router, apply its intent to a local selection only.
  def routed(route)
    return unless route&.data? && route.property.nil? && EXPLICIT_REFERENCE.match?(@text)

    period = PERIODS.find { |_, pattern| @text.match?(/\b#{pattern}\b/) }&.first
    if MONEY.include?(route.intent)
      return for_money(period, projected: @text.match?(/\b(?:will|would|vou|previst[oa])\b/))
    end
    return conflicts(period) if route.intent == "schedule_conflicts"
    return pending(period) if route.intent == "pending_requests"

    :clarification
  end

  private

  def resolve_subject(subject, timeframe)
    return repeat(timeframe) if timeframe && subject.empty?
    return for_money(timeframe) if COST_REFERENCE.match?(subject)
    return forecast(timeframe) if timeframe && FORECAST.match?(subject)
    return pending(timeframe) if PENDING.match?(subject)
    return conflicts(timeframe) if CONFLICTS.match?(subject)
    return same_property(timeframe) if PROPERTY_REFERENCE.match?(subject)
    return :clarification if BARE_REFERENCE.match?(subject)

    booking_reference(subject, timeframe) || (named_property(subject, timeframe) if CONNECTOR.match?(@text))
  end

  def valid_context(context)
    return unless context.is_a?(Hash) && TOPICS.include?(context["intent"])
    return unless AssistantRouter.supports?(@user.role, context["intent"])
    return unless AssistantRouter::TIMEFRAMES.include?(context["timeframe"])

    context
  end

  def repeat(timeframe)
    return :clarification unless @context

    intent = @context.fetch("intent")
    return :clarification if %w[request_cleaning cancel_cleaning review_cleaning].include?(intent)

    selection = inherited.except("booking_id", "booking_ids")
    if intent == "pending_requests" && @user.cleaner?
      return plan("cleanings", timeframe, selection.merge("pending_only" => true))
    end

    plan(intent, timeframe, selection)
  end

  def for_money(timeframe, projected: true)
    return :clarification unless booking_list?

    if SINGULAR.match?(@text)
      id = unique_booking_id
      return :clarification unless id

      plan(money_intent, timeframe, inherited.except("booking_ids").merge("booking_id" => id, "projected" => projected))
    else
      ids = displayed_ids
      return :clarification if ids.empty? && !timeframe

      selected_ids = ids unless timeframe
      selection = inherited.except("booking_id").merge("booking_ids" => selected_ids, "projected" => projected)
      plan(money_intent, timeframe, selection)
    end
  end

  def forecast(timeframe)
    selection = MONEY.include?(@context&.fetch("intent", nil)) ? inherited.except("booking_id", "booking_ids") : {}
    plan(money_intent, timeframe, selection.merge("projected" => true))
  end

  def money_intent
    return if @user.host? && @text.match?(/\b(?:earn|ganhar|receber)\b/)
    return if @user.cleaner? && @text.match?(/\b(?:cost|pay|gastar|pagar|custam?)\b/)

    @user.host? ? "cleaning_expenses" : "earnings"
  end

  def pending(timeframe)
    return :clarification unless @context
    if @context["intent"] == "cleaning_needed"
      return plan("cleaning_needed", timeframe, inherited.merge("pending_only" => true))
    end
    return :clarification unless booking_list? && (timeframe || displayed_ids.any?)

    selected = if timeframe
                 inherited.except("booking_id", "booking_ids")
               else
                 inherited.merge("booking_ids" => displayed_ids)
               end
    plan("cleanings", timeframe, selected.merge("pending_only" => true))
  end

  def conflicts(timeframe)
    return :clarification unless @user.cleaner? && booking_list? && (timeframe || displayed_ids.any?)

    ids = displayed_ids unless timeframe
    plan("schedule_conflicts", timeframe, inherited.except("booking_id").merge("booking_ids" => ids))
  end

  def same_property(timeframe)
    return :clarification unless @context

    id = @context["property_id"] || scoped_booking(unique_booking_id)&.property_id
    return :clarification unless id

    plan(@context.fetch("intent"), timeframe, inherited.except("booking_id", "booking_ids").merge("property_id" => id))
  end

  def named_property(subject, timeframe)
    return unless @context

    name = subject.sub(/\A(?:at|for|no|na|em|para)\s+/, "").delete('"')
    property = AssistantDesk.new(@user).context_property(name)
    return :clarification if name != subject && !property
    return unless property

    selection = inherited.except("booking_id", "booking_ids").merge("property_id" => property.id)
    plan(@context.fetch("intent"), timeframe, selection)
  end

  def booking_reference(subject, timeframe)
    ordinal = ORDINALS.find { |pattern, _| subject.match?(pattern) }
    return unless DETAIL.match?(subject)

    id = ordinal ? Array(@context&.[]("shown_ids"))[ordinal.last] : unique_booking_id
    return :clarification unless scoped_booking(id)

    intent = subject.match?(/\A(?:(?:can i )?cancel|cancele|posso cancelar)\b/) ? "cancel_cleaning" : "cleanings"
    plan(intent, timeframe || "all", { "booking_id" => id })
  end

  def scoped_booking(id)
    Pundit.policy_scope!(@user, Booking).find_by(id: id) if id.is_a?(Integer)
  end

  def unique_booking_id
    @context&.fetch("booking_id", nil) || (displayed_ids.first if displayed_ids.one?)
  end

  def displayed_ids
    ids = @context&.values_at("booking_id", "shown_ids", "booking_ids")&.find(&:present?)
    Array(ids).grep(Integer).first(AssistantDesk::LIMIT)
  end

  def booking_list?
    @context && (BOOKING_LISTS.include?(@context["intent"]) ||
      @context["booking_ids"].present? || @context["booking_id"].present?)
  end

  def inherited
    @context.slice("property_id", "booking_id", "booking_ids", "pending_only", "projected")
  end

  def plan(intent, timeframe, selection, date: nil)
    return :clarification unless AssistantRouter.supports?(@user.role, intent)

    period = timeframe || @context&.fetch("timeframe") || "upcoming"
    route = AssistantRouter::Route.new(intent: intent, timeframe: period,
                                       date: date, start_time: nil, end_time: nil, property: nil, selection: nil)
    Plan.new(route, selection.compact)
  end
end
