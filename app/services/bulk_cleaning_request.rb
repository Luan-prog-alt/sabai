class BulkCleaningRequest
  MAX_PERIODS = 10
  REPEAT_WINDOW = 2.minutes
  Period = Data.define(:index, :cleaner_id, :starts_at, :ends_at, :note)

  class Invalid < StandardError
    attr_reader :index

    def initialize(message, index: nil)
      @index = index
      super(message)
    end
  end

  def initialize(host:, property:, entries:)
    @host = host
    @property = property
    @entries = entries
  end

  def call
    raise ActiveRecord::RecordNotFound unless @property.user_id == @host.id

    periods = validated_periods
    @property.with_lock do
      cleaners = User.cleaners.where(id: periods.map(&:cleaner_id)).order(:id).lock.index_by(&:id)
      periods.map { |period| request(period, cleaners[period.cleaner_id]) }
    end
  end

  private

  def validated_periods
    raise Invalid, "Choose between 2 and #{MAX_PERIODS} cleanings." unless (2..MAX_PERIODS).cover?(@entries.size)

    periods = @entries.each_with_index.map do |entry, index|
      cleaner_id = Integer(entry[:cleaner_id].to_s, 10, exception: false)
      window = User.booking_window(entry[:starts_at], entry[:ends_at])
      raise Invalid.new("Choose a valid period on a single day.", index: index) unless window
      raise Invalid.new("Choose a cleaner for this period.", index: index) unless cleaner_id&.positive?

      Period.new(index, cleaner_id, *window, entry[:note])
    end
    periods.sort_by(&:starts_at).each_cons(2) do |first, second|
      next if second.starts_at >= first.ends_at

      raise Invalid.new("This period overlaps another cleaning in this request.", index: second.index)
    end
    periods
  end

  def request(period, cleaner)
    raise Invalid.new("This cleaner is no longer available.", index: period.index) unless cleaner

    duplicate = @property.bookings.exists?(cleaner: cleaner, starts_at: period.starts_at, ends_at: period.ends_at,
                                           created_at: REPEAT_WINDOW.ago..)
    raise Invalid.new("A request for this cleaner and period was just sent.", index: period.index) if duplicate

    Booking.request!(host: @host, cleaner: cleaner, property: @property,
                     attributes: { starts_at: period.starts_at, ends_at: period.ends_at, note: period.note })
  rescue ActiveRecord::RecordInvalid => e
    raise Invalid.new(e.record.errors.full_messages.to_sentence, index: period.index)
  end
end
