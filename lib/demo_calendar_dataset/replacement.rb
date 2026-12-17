class DemoCalendarDataset
  class Replacement
    CONFIRMATION = "DEMO-CAL-01.3".freeze
    ANA_EMAIL = "ana.host@sabai.test".freeze
    FABIO_EMAIL = "fabio.cleaner@sabai.test".freeze
    DIEGO_EMAIL = "diego.cleaner@sabai.test".freeze
    LEGACY_NOTE = "#{LABEL} cleaning annex 18 11:00".freeze
    CANCELLATION_NOTE = "#{CONFIRMATION} cancelled turnover".freeze

    def self.correct_existing!
      ana = User.find_by!(email: ANA_EMAIL, role: :host)
      fabio = User.find_by!(email: FABIO_EMAIL, role: :cleaner)
      property = ana.properties.find_by!(name: Properties::ANNEX_NAME, notes: LABEL)
      property.with_lock do
        fabio.with_lock do
          plan = new(property, fabio)
          plan.preview
          plan.apply!(correct_legacy: true)
        end
      end
    end

    def initialize(property, fabio, planned_stays: [])
      @property = property
      @fabio = fabio
      @starts_at = DAY.in_time_zone.change(hour: 11)
      @ends_at = @starts_at + 2.hours
      @planned_stays = planned_stays.select { |stay| stay.property == property }
    end

    def preview
      verify_turnover!
      @legacy = matching_booking(LEGACY_NOTE, @fabio, %w[pending declined])
      @diego = User.find_by(email: DIEGO_EMAIL, role: :cleaner)
      raise Conflict, "Missing verified former cleaner #{DIEGO_EMAIL}." unless @diego

      @cancellation = matching_booking(CANCELLATION_NOTE, @diego, %w[accepted cancelled])
      verify_open_slot!
      verify_cancellation!
      puts "Correction required: decline legacy booking ##{@legacy.id} without a notification." if requires_correction?
      action = @cancellation&.cancelled? ? "preserve" : "prepare"
      puts "#{@property.name} 18 Dec 11:00–13:00: #{action} Diego’s cancellation."
    end

    def requires_correction?
      @legacy&.pending?
    end

    def apply!(correct_legacy: false)
      if requires_correction?
        raise Conflict, "Use the #{CONFIRMATION} correction for the legacy request." unless correct_legacy

        @legacy.with_lock do
          verified = matching_booking(LEGACY_NOTE, @fabio, %w[pending])
          unless verified == @legacy && Pundit.policy!(@fabio, @legacy).decline?
            raise Conflict, "Legacy booking changed; rerun the preview."
          end

          @legacy.decline!(notify: false)
        end
      end
      return if @cancellation&.cancelled?

      # Seed a formerly confirmed appointment without releasing anyone else's requests.
      booking = @cancellation || create_confirmed!(CANCELLATION_NOTE)
      raise Conflict, "Diego is not authorized to cancel the fixture." unless Pundit.policy!(@diego, booking).cancel?

      booking.cancel!(actor: @diego)
    end

    def prepare_timed!(note, delay:)
      preview
      raise Conflict, "Apply the #{CONFIRMATION} legacy request correction first." if requires_correction?
      if ScheduleClock.now(at: Time.current + delay.seconds) > @starts_at - 4.hours
        raise Conflict, BookingTransitions::CANCELLATION_POLICY_MESSAGE
      end

      create_confirmed!(note)
    end

    private

    def create_confirmed!(note)
      @property.bookings.create!(
        cleaner: @diego, starts_at: @starts_at, ends_at: @ends_at, status: :accepted, note: note
      )
    end

    def verify_turnover!
      unless @property.user.email == ANA_EMAIL && @property.notes == LABEL && @property.name == Properties::ANNEX_NAME
        raise Conflict, "The replacement must use Ana’s marked demo property."
      end

      stays = @property.reservations.where(check_in_at: ...@starts_at.end_of_day, check_out_at: @starts_at..).to_a +
              @planned_stays
      departure = stays.find { |stay| stay.check_out_at == @starts_at }
      arrival = stays.select { |stay| stay.check_in_at >= @starts_at }.min_by(&:check_in_at)
      occupied = stays.any? { |stay| stay.check_in_at < @ends_at && stay.check_out_at > @starts_at }
      if !occupied && departure && arrival && arrival.check_in_at.to_date == DAY &&
         @property.cleaning_duration_minutes == 120 && departure.turnover_fits_before?(arrival.check_in_at)
        return
      end

      raise Conflict, "No verified 11:00–13:00 replacement window in the Estúdio do Arco turnover."
    end

    def matching_booking(note, cleaner, statuses)
      bookings = @property.bookings.where(note: note).to_a
      return if bookings.empty?

      booking = bookings.first
      if bookings.one? && booking.cleaner == cleaner && booking.starts_at == @starts_at &&
         booking.ends_at == @ends_at && statuses.include?(booking.status) && !booking.review
        return booking
      end

      raise Conflict, "Booking marked #{note} does not match the verified demo fixture."
    end

    def verify_open_slot!
      fits = @fabio.cleaner_profile_complete? && Properties.new(@property.user, @fabio).serves?(@property) &&
             User.available_for(@starts_at, @ends_at).exists?(@fabio.id)
      overlaps = Booking.where(status: Booking::ACTIVE_STATUSES).overlapping(@starts_at, @ends_at)
                        .where.not(id: [@legacy, @cancellation].compact.map(&:id))
      return if fits && !overlaps.where(cleaner: @fabio).or(overlaps.where(property: @property)).exists?

      raise Conflict, "Fabio or Estúdio do Arco has another commitment or is ineligible for 11:00–13:00."
    end

    def verify_cancellation!
      if @cancellation&.cancelled?
        return if Notification.exists?(recipient: @property.user, actor: @diego, notifiable: @cancellation,
                                       event_key: "booking_cancelled_by_cleaner")
        # Timed preparation verifies this fixture before clearing its old notification.
        return if TimedCancellation.prepared_for?(@cancellation)

        raise Conflict, "The existing cancellation has no matching host notification from Diego."
      end

      candidate = @cancellation || Booking.new(property: @property, cleaner: @diego, status: :accepted,
                                               starts_at: @starts_at, ends_at: @ends_at)
      available = User.available_for(@starts_at, @ends_at, exclude_booking_id: @cancellation&.id).exists?(@diego.id)
      return if @diego.cleaner_profile_complete? && available && candidate.can_cancel?

      raise Conflict, "Diego is unavailable or the four-hour cancellation deadline has passed."
    end
  end
end
