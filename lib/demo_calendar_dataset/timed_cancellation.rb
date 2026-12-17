class DemoCalendarDataset
  class TimedCancellation
    CONFIRMATION = "DEMO-CAL-01.3-TIMED".freeze
    NOTE_PREFIX = "#{CONFIRMATION} turnover delay=".freeze
    NOTE = /\A#{Regexp.escape(NOTE_PREFIX)}([1-9]\d*)\z/
    DEFAULT_DELAY = 10
    MAX_DELAY = 120
    class Invalid < StandardError; end

    def self.arm!(delay:, rearm: false)
      raise Invalid, "Delay must be between 1 and #{MAX_DELAY} seconds." unless delay.between?(1, MAX_DELAY)

      ana = User.find_by!(email: Replacement::ANA_EMAIL, role: :host)
      fabio = User.find_by!(email: Replacement::FABIO_EMAIL, role: :cleaner)
      property = ana.properties.find_by!(name: Properties::ANNEX_NAME, notes: LABEL)
      property.with_lock do
        active = bookings(ana).where(status: Booking::ACTIVE_STATUSES).to_a
        if active.any?
          if active.one? && active.first.accepted? && delay_for(active.first) == delay
            clear_stale_notifications!(ana, property)
            next active.first
          end

          raise Invalid, "An armed booking already exists. Let it finish before rearming."
        end
        if bookings(ana).exists? && !rearm
          raise Invalid, "A timed rehearsal already ran. Use the explicit REARM confirmation."
        end

        booking = Replacement.new(property, fabio).prepare_timed!("#{NOTE_PREFIX}#{delay}", delay: delay)
        clear_stale_notifications!(ana, property)
        booking
      end
    end

    def self.prepared_for?(booking)
      bookings(booking.host).where(property_id: booking.property_id, cleaner_id: booking.cleaner_id,
                                   status: %i[accepted cancelled]).any? { |previous| delay_for(previous) }
    end

    def self.dashboard(user)
      return unless demo_host?(user)

      booking = bookings(user).where(status: %i[accepted cancelled]).order(id: :desc).first
      delay = booking && delay_for(booking)
      return unless delay
      return { key: booking.id, delay: 0 } if booking.cancelled?

      due = Time.current + delay.seconds
      return unless booking.can_cancel?(actor: booking.cleaner, now: ScheduleClock.now(at: due))

      token = verifier.generate([user.id, booking.id, due.to_f], expires_in: (delay + 120).seconds)
      { key: booking.id, delay: delay * 1000, token: token }
    end

    def self.cancel!(user, token)
      payload = verifier.verified(token)
      raise Invalid unless demo_host?(user) && payload && payload.first == user.id && Time.current.to_f >= payload.last

      booking = bookings(user).find(payload[1])
      booking.property.with_lock do
        booking.with_lock do
          verified = bookings(user).exists?(booking.id) && delay_for(booking)
          raise Invalid unless verified && Pundit.policy!(user, booking).show?

          if booking.cancelled?
            next false if Notification.exists?(recipient: user, actor: booking.cleaner, notifiable: booking,
                                               event_key: "booking_cancelled_by_cleaner")

            raise Invalid
          end

          raise Invalid unless booking.accepted? && Pundit.policy!(booking.cleaner, booking).cancel?

          booking.cancel!(actor: booking.cleaner)
          true
        end
      end
    end

    def self.demo_host?(user)
      user.host? && user.email == Replacement::ANA_EMAIL
    end

    def self.clear_stale_notifications!(user, property)
      stale = fixture_bookings(user).where(property: property, status: :cancelled).select do |booking|
        booking.note == Replacement::CANCELLATION_NOTE || delay_for(booking)
      end
      return unless stale.any?

      Notification.where(recipient: user, actor: User.cleaners.where(email: Replacement::DIEGO_EMAIL),
                         notifiable: stale, event_key: "booking_cancelled_by_cleaner").delete_all
    end

    def self.fixture_bookings(user)
      properties = user.properties.where(name: Properties::ANNEX_NAME, notes: LABEL)
      cleaner = User.cleaners.where(email: Replacement::DIEGO_EMAIL)
      start = DAY.in_time_zone.change(hour: 11)
      Booking.where(property: properties, cleaner: cleaner, starts_at: start, ends_at: start + 2.hours)
    end

    def self.bookings(user)
      fixture_bookings(user).where("bookings.note LIKE ?", "#{NOTE_PREFIX}%")
    end

    def self.delay_for(booking)
      match = booking.note&.match(NOTE)
      value = match&.[](1)&.to_i
      value if value&.between?(1, MAX_DELAY)
    end

    def self.verifier
      Rails.application.message_verifier("sabai-timed-cancellation")
    end

    private_class_method :demo_host?, :clear_stale_notifications!, :fixture_bookings, :bookings, :delay_for, :verifier
  end
end
