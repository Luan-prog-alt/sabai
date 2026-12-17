class DemoCalendarDataset
  class Reservations
    attr_reader :records

    def initialize(properties, &report)
      @properties = properties
      @report = report
      @records = []
    end

    # [arrival day, departure day, optional departure hour, optional arrival hour]. Candidate stays are tried in order.
    STAYS = {
      studio: [[17, 19, 13], [19, 21], [1, 4], [5, 8], [24, 28], [9, 12], [13, 16], [28, 31]],
      apartment: [[2, 5], [7, 10, 9], [12, 14], [20, 23], [26, 30], [15, 17], [23, 26]],
      live: [[16, 18], [18, 22, nil, 19], [5, 8], [10, 14], [23, 27], [1, 4], [28, 31]],
      annex: [[16, 18], [18, 21], [2, 5], [8, 11], [23, 27], [28, 31], [12, 15]]
    }.freeze

    def plan
      total = 0
      STAYS.each do |key, options|
        property = @properties.fetch(key)
        existing = december_stays(property)
        planned = options.filter_map.with_index do |(arrival, departure, checkout_hour, checkin_hour), index|
          required = key == :live && index < 2
          next if !required && existing.size + @records.count { |stay| stay.property == property } >= 5

          flexible = key == :studio && index < 2
          plan_stay(property, at(arrival, checkin_hour || 15), at(departure, checkout_hour || 11),
                    required: required, flexible: flexible)
        end
        count = existing.size + planned.size
        puts "#{property.name}: #{count} December reservations"
        total += count
      end
      return if total.between?(18, 24)

      @report.call("Ana's projected reservation count is #{total}; target is 18–24.", true)
    end

    def guest_conflict?(property, start, finish)
      stays_overlapping?(property, start, finish + property.cleaning_buffer_minutes.minutes)
    end

    private

    def december_stays(property)
      return [] if property.new_record?

      property.reservations.where(check_in_at: ...Date.new(2027, 1, 1).in_time_zone, check_out_at: at(1, 0)..).to_a
    end

    def plan_stay(property, start, finish, required:, flexible:)
      dates = "#{start.day}–#{finish.day}"
      key = "#{LABEL}-dec-#{start.day}-#{finish.day}"
      return if property.reservations.exists?(check_in_at: start, check_out_at: finish)

      key_taken = property.reservations.exists?(demo_key: key)
      occupied = stays_overlapping?(property, start, finish) ||
                 property.bookings.where(status: OCCUPYING_STATUSES).overlapping(start, finish).exists?
      if flexible && occupied && !key_taken
        puts "#{property.name} #{dates}: preserve the existing calendar and consider the remaining dates."
        return
      end
      if key_taken || occupied
        @report.call("Stay #{dates} at #{property.name}: an existing stay or cleaning overlaps.", required)
        return
      end

      Reservation.new(property: property, check_in_at: start, check_out_at: finish, demo_key: key,
                      source: "demo").tap do |stay|
        @records << stay
      end
    end

    def stays_overlapping?(property, start, finish)
      return true if property.reservations.where("check_in_at < ? AND check_out_at > ?", finish, start).exists?

      @records.any? do |stay|
        stay.property == property && (stay.check_in_at...stay.check_out_at).overlap?(start...finish)
      end
    end

    def at(day, hour)
      Time.zone.local(2026, 12, day, hour)
    end
  end
end
