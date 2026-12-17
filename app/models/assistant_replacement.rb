# Prepares a replacement from the host's calendar and repeats the safety checks on confirmation.
class AssistantReplacement
  extend AssistantScheduleGapRouting

  TTL = 5.minutes
  Target = Data.define(:cancellation, :turnover)
  class Stale < StandardError; end

  REPLACEMENT = /\b(?:replac\w*|substitu\w*|repor)\b/
  CLEANING = /\b(?:cancel\w*|cleaning|cleaner|limpeza|profissional|diarista|faxina)\b/

  def self.route(user, text)
    return unless user.host?

    phrase = AssistantLanguage.normalize(text)
    return unless REPLACEMENT.match?(phrase) && CLEANING.match?(phrase)

    property = Pundit.policy_scope!(user, Property).find do |candidate|
      phrase.include?(AssistantLanguage.normalize(candidate.name))
    end
    phrase = phrase.sub(AssistantLanguage.normalize(property.name), "") if property
    dates = phrase.to_enum(:scan, AssistantScheduleGapRouting::SCHEDULE_DATE).map { Regexp.last_match[0] }
    return if dates.many?

    timeframe = AssistantFollowUp::PERIODS.find { |_, pattern| phrase.match?(/\b#{pattern}\b/) }&.first
    AssistantRouter::Route.new(intent: "replace_cleaning", timeframe: timeframe || "upcoming", property: property&.name,
                               date: (schedule_date(dates.first) if dates.one?), start_time: nil, end_time: nil,
                               selection: nil)
  rescue Date::Error
    nil
  end

  def initialize(host, now: ScheduleClock.now)
    @host = host
    @now = now
  end

  def targets(range:, property_id: nil, cancellation_ids: nil)
    return [] unless @host.host?

    bookings = cancellations.where(starts_at: range)
    bookings = bookings.where(property_id: property_id) if property_id
    bookings = bookings.where(id: cancellation_ids) if cancellation_ids
    bookings.includes(:property, :cleaner).order(:starts_at, :id).filter_map { |booking| target(booking) }
  end

  def window_for(turnover)
    return unless turnover.next_arrival && turnover.confirmed_cleanings.empty?

    window = turnover.suggested_cleaning_window(now: @now)
    return unless window
    return if turnover.related_cleanings.any? do |booking|
      booking.starts_at < window.last && booking.ends_at > window.first
    end

    window
  end

  def recommend(target, window)
    property = target.cancellation.property
    ids = available_cleaners(window).where.not(id: target.cancellation.cleaner_id)
                                    .includes(:service_areas).filter_map do |cleaner|
      cleaner.id if CleanerOpportunityMatches.serves?(cleaner, property)
    end
    CleanerRecommender.recommend(property: property, cleaners: User.cleaners.where(id: ids), prefer_nearby: true)
  end

  def offer(target, window, cleaner)
    { "nonce" => SecureRandom.hex(16), "at" => Time.current.to_i, "booking_id" => target.cancellation.id,
      "cleaner_id" => cleaner.id, "checkout_id" => target.turnover.departure.reservation.id,
      "arrival_id" => target.turnover.next_arrival.reservation.id, "starts_at" => window.first.to_i,
      "ends_at" => window.last.to_i, "price" => cleaner.price_per_cleaning }
  end

  def prepared_candidate(target, window, offer)
    return unless offer

    cleaner = User.cleaners.find_by(id: offer["cleaner_id"])
    cleaner if cleaner && current_offer?(offer, target, window, cleaner, target.cancellation.property)
  end

  def confirm!(offer)
    cancellation = cancellations.find_by(id: offer.fetch("booking_id"))
    cleaner = User.cleaners.find_by(id: offer.fetch("cleaner_id"))
    raise Stale unless cancellation && cleaner

    property = cancellation.property
    Pundit.authorize(@host, Booking.new(property: property), :create?)
    property.with_lock do
      cleaner.with_lock do
        current = target(cancellation.reload)
        window = current && window_for(current.turnover)
        raise Stale unless current_offer?(offer, current, window, cleaner, property)

        Booking.request!(host: @host, cleaner: cleaner, property: property,
                         attributes: { starts_at: window.first, ends_at: window.last })
      end
    end
  end

  private

  def cancellations
    events = Notification.where(recipient: @host, event_key: "booking_cancelled_by_cleaner", notifiable_type: "Booking")
    Pundit.policy_scope!(@host, Booking).cancelled.where(id: events.select(:notifiable_id))
  end

  def target(booking)
    return unless booking.cancelled? && booking.starts_at > @now

    day = booking.starts_at.to_date
    properties = Pundit.policy_scope!(@host, Property).where(id: booking.property_id)
    bookings = Pundit.policy_scope!(@host, Booking)
    calendar = HostCalendar.new(properties: properties, bookings: bookings, date: day, days: day..day)
    turnover = calendar.turnovers(day).find do |candidate|
      calendar.bookings_for_turnover(candidate, [booking]).any?
    end
    Target.new(booking, turnover) if turnover
  end

  def available_cleaners(window)
    User.available_for(*window).with_complete_cleaner_profile
  end

  def current_offer?(offer, target, window, cleaner, property)
    return false unless window && offer["at"].between?(TTL.ago.to_i, Time.current.to_i)
    return false unless target.turnover.departure.reservation.id == offer["checkout_id"] &&
                        target.turnover.next_arrival.reservation.id == offer["arrival_id"]
    return false unless window.map(&:to_i) == offer.values_at("starts_at", "ends_at")
    return false unless cleaner.price_per_cleaning == offer["price"] && cleaner.id != target.cancellation.cleaner_id
    return false unless CleanerOpportunityMatches.serves?(cleaner, property)
    return false unless available_cleaners(window).exists?(cleaner.id)

    !property.bookings.where(cleaner: cleaner, starts_at: window.first, ends_at: window.last)
             .where(created_at: Time.at(offer["at"])..).exists?
  end
end
