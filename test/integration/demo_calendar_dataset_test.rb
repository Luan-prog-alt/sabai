require "test_helper"
require_relative "../support/booking_test_helpers"

class DemoCalendarDatasetTest < ActiveSupport::TestCase
  include BookingTestHelpers

  setup do
    travel_to Time.utc(2026, 12, 16, 15)
    @ana = create_user(:host, "ana.host@sabai.test")
    @bruno = create_user(:host, "bruno.host@sabai.test")
    @fabio = create_user(:cleaner, "fabio.cleaner@sabai.test", neighborhoods: "Centro, Lapa")
    @diego = create_user(:cleaner, "diego.cleaner@sabai.test", neighborhoods: "Botafogo, Flamengo")
    create_availability(@diego, DemoCalendarDataset::DAY.wday)
    (0..6).each { |day| create_availability(@fabio, day) }
    @studio = create_property(@ana, name: "Copacabana Studio", address: "Rua Exemplo, 100, ap 301",
                                    neighborhood: "Copacabana")
    @apartment = create_property(@ana, name: "Ipanema Two Bedroom", address: "Rua Modelo, 250, ap 502",
                                       neighborhood: "Ipanema")
  end

  test "dry runs are read-only and the committed fixture plan is idempotent" do
    assert_no_changes -> { counts } do
      output, = capture_io { DemoCalendarDataset.new.run }
      assert_match(/dry run.*fictional/, output)
      assert_match(/20 new reservations, 14 new cleanings, 4 new jobs/, output)
    end

    capture_io { DemoCalendarDataset.new.run(apply: true) }
    assert_equal 4, @ana.properties.count
    assert_equal 20, ana_stays.count
    @ana.properties.each do |property|
      property.reservations.order(:check_in_at).each_cons(2) do |first, second|
        assert_operator first.check_out_at, :<=, second.check_in_at
      end
    end
    completed = @fabio.cleaner_bookings.completed
    assert_equal 7, completed.count
    assert_equal 700, completed.sum(:price)
    completed.includes(:tasks).each do |booking|
      assert booking.completed_manual?
      assert booking.tasks.all?(&:done?)
      assert_equal ScheduleClock.instant(booking.ends_at), booking.completed_at
      assert_operator booking.created_at, :<, booking.started_at
    end

    assert_no_changes -> { counts } do
      output, = capture_io { DemoCalendarDataset.new.run(apply: true) }
      assert_includes output, "0 new reservations, 0 new cleanings, 0 new jobs"
    end
  end

  test "the board and assistant see the intended schedule and service-area differences" do
    capture_io { DemoCalendarDataset.new.run(apply: true) }
    travel_to ScheduleClock.instant(Time.zone.local(2026, 12, 18, 7))
    range = Time.zone.local(2026, 12, 18).all_day
    jobs = JobPost.all.index_by { |job| job.note.split.last }
    assert jobs.fetch("outside").fits?(@fabio)
    refute jobs.fetch("busy").fits?(@fabio)
    matches = CleanerOpportunityMatches.new(@fabio).call(range: range).index_by(&:job_post_id)
    assert_equal [jobs.fetch("morning").id, jobs.fetch("live").id], matches.keys
    assert_empty matches.fetch(jobs.fetch("morning").id).pending_request_ids
    assert_empty matches.fetch(jobs.fetch("live").id).pending_request_ids

    gaps = CleanerScheduleGaps.new(@fabio).call(range: range)
    assert_equal([["10:00", "13:30"], ["15:30", "18:00"]],
                 gaps.map { |gap| [gap.starts_at.strftime("%H:%M"), gap.ends_at.strftime("%H:%M")] })
    result = AssistantQuestion.new(@fabio, "What cleaning jobs fit my schedule on December 18?").result
    assert_equal "schedule_opportunities", result.intent
    assert_equal %i[appointment opportunity appointment opportunity], result.card.map_entries.map(&:kind)
    assert(result.card.map_entries.all?(&:coordinates))

    live_job = jobs.fetch("live")
    application = JobApplication.submit!(job_post: live_job, cleaner: @fabio, proposed_price: live_job.suggested_price)
    hired = live_job.hire!(application)
    assert hired.accepted?
    assert_equal @ana, hired.host
    assert_empty @fabio.cleaner_bookings.pending
  end

  test "unrelated Ana properties coexist with the four scenario properties" do
    properties = ["Flat 01", "Beach House", "Pousada Spazio", "Boat Guaruja", "APT 101"].map do |name|
      create_property(@ana, name: name)
    end
    flat = properties.first
    stay = flat.reservations.create!(check_in_at: Time.zone.local(2026, 12, 23, 15),
                                     check_out_at: Time.zone.local(2026, 12, 25, 11))
    cleaning = booking(flat, 25, 11, :accepted)
    protected_records = [*properties, stay, cleaning, *cleaning.tasks]
    original_attributes = protected_records.map(&:attributes)

    assert_no_changes -> { counts } do
      output, = capture_io { DemoCalendarDataset.new.run }
      names = properties.map(&:name).sort.join(", ")
      assert_includes output, "Preserve Ana's unrelated properties: #{names}"
      assert_includes output, "20 new reservations, 14 new cleanings, 4 new jobs"
    end

    assert_difference -> { @ana.properties.count }, 2 do
      capture_io { DemoCalendarDataset.new.run(apply: true) }
    end
    scenario = @ana.properties.where.not(id: properties.map(&:id))
    expected_names = ["Copacabana Studio", "Estúdio do Arco", "Ipanema Two Bedroom", "Janela do Porto"]
    assert_equal expected_names, scenario.order(:name).pluck(:name)
    assert_equal 20, Reservation.where(property: scenario).count

    assert_no_changes -> { counts } do
      output, = capture_io { DemoCalendarDataset.new.run(apply: true) }
      assert_includes output, "0 new reservations, 0 new cleanings, 0 new jobs"
    end
    assert_equal original_attributes, protected_records.map(&:reload).map(&:attributes)
    assert_equal [stay.id], flat.reservations.ids
    assert_equal [cleaning.id], flat.bookings.ids
  end

  test "preserves Ana's conflict and pending request, unrelated bookings and REV-02 reviews" do
    conflict_a = create_stay(16, 15, 19, 13)
    conflict_b = create_stay(19, 15, 22, 11)
    pending = booking(@apartment, 17, 11, :pending)
    existing = booking(@studio, 25, 11, :accepted)
    host = create_user(:host, "rev02-host-1@sabai.test", name: "Marina Costa")
    property = create_property(host, name: "REV-02 Apartment 1", neighborhood: "Ipanema",
                                     notes: DemoReviewDataset::PROPERTY_NOTE)
    history = booking(property, 17, 11, :completed)
    HistoricalDemoCleaning.backdate!(history, history.starts_at - 1.month)
    review = history.create_review!(rating: 5, comment: "Original review")
    protected_records = [conflict_a, conflict_b, pending, existing, property, history, review, *@fabio.availabilities]
    attributes = protected_records.map(&:attributes)

    capture_io { DemoCalendarDataset.new.run(apply: true) }

    assert_equal attributes, protected_records.map(&:reload).map(&:attributes)
    assert_equal [pending.id], @fabio.cleaner_bookings.pending.ids
    calendar = HostCalendar.new(properties: @ana.properties, bookings: Booking.all, date: Date.new(2026, 12, 19))
    assert_includes calendar.turnovers(Date.new(2026, 12, 19)).map(&:event), :turnover_conflict
    assert @fabio.cleaner_bookings.accepted.joins(:property).where(properties: { user_id: host.id }).exists?
  end

  test "reuses Copacabana stays and plans Ipanema stays around the existing calendar" do
    departure = create_stay(16, 15, 20, 13)
    arrival = create_stay(20, 15, 22, 11)
    ipanema_stay = @apartment.reservations.create!(
      check_in_at: Time.zone.local(2026, 12, 10, 15), check_out_at: Time.zone.local(2026, 12, 12, 9, 30)
    )
    travel_to Time.utc(2026, 12, 6, 15)
    earlier_cleaning = booking(@apartment, 10, 10, :in_progress)
    later_cleaning = booking(@apartment, 12, 10, :accepted)
    travel_to Time.utc(2026, 12, 16, 15)
    existing = [departure, arrival, ipanema_stay, earlier_cleaning, later_cleaning]
    snapshot = existing.map(&:attributes)

    assert_no_changes -> { counts } do
      output, = capture_io { DemoCalendarDataset.new.run }
      assert_equal 2, output.scan("preserve the existing calendar").size
      assert_no_match(/Conflict: Stay/, output)
      assert_includes output, "17 new reservations, 14 new cleanings, 4 new jobs"
    end

    capture_io { DemoCalendarDataset.new.run(apply: true) }

    assert_equal snapshot, existing.map(&:reload).map(&:attributes)
    earlier_stay = @apartment.reservations.find_by!(check_in_at: Time.zone.local(2026, 12, 7, 15))
    assert_operator earlier_stay.check_out_at, :<, earlier_cleaning.starts_at
    later_stay = @apartment.reservations.find_by!(check_in_at: Time.zone.local(2026, 12, 12, 15))
    assert_operator later_stay.check_in_at, :>, later_cleaning.ends_at
    calendar = HostCalendar.new(properties: @ana.properties, bookings: Booking.all, date: Date.new(2026, 12, 20))
    assert_includes calendar.turnovers(Date.new(2026, 12, 20)).map(&:event), :turnover_conflict
  end

  test "reuses and renames a marked legacy property without writing during preview" do
    legacy = create_property(@ana, name: "DEMO-CAL-01 Janela do Porto", neighborhood: "Centro",
                                   notes: DemoCalendarDataset::LABEL)
    legacy.update!(use_structured_address: true, country_code: "BR", city: "Rio de Janeiro", state: "RJ",
                   street: "Rua Fictícia", street_number: "42", postal_code: "20000000")

    assert_no_changes -> { [counts, legacy.reload.attributes] } do
      output, = capture_io { DemoCalendarDataset.new.run }
      assert_includes output, "Janela do Porto: 5 December reservations"
      assert_no_match(/DEMO-CAL-01 Janela do Porto/, output)
    end

    capture_io { DemoCalendarDataset.new.run(apply: true) }
    assert_equal "Janela do Porto", legacy.reload.name
    assert_equal DemoCalendarDataset::LABEL, legacy.notes
    assert_equal 4, @ana.properties.count

    assert_no_changes -> { counts } do
      capture_io { DemoCalendarDataset.new.run(apply: true) }
    end
  end

  test "reports an occupied presentation slot and applies nothing" do
    existing = booking(@studio, 18, 8, :accepted)
    attributes = existing.attributes
    assert_no_changes -> { counts } do
      capture_io do
        error = assert_raises(DemoCalendarDataset::Conflict) { DemoCalendarDataset.new.run(apply: true) }
        assert_match(/morning 18 08:00.*outside working hours or booked/, error.message)
      end
    end
    assert_equal attributes, existing.reload.attributes
  end

  test "reuses a verified REV-02 property when it fits Fabio's area" do
    @fabio.update!(neighborhoods: "Ipanema")
    host = create_user(:host, "rev02-host-1@sabai.test", name: "Marina Costa")
    property = create_property(host, name: "REV-02 Apartment 1", neighborhood: "Ipanema",
                                     notes: DemoReviewDataset::PROPERTY_NOTE)

    assert_no_changes -> { Property.count } do
      assert_equal property, DemoCalendarDataset::Properties.new(@ana, @fabio).call.fetch(:morning)
    end
  end

  private

  def counts
    [User, Property, Reservation, Booking, Task, Review, JobPost, Notification].map(&:count)
  end

  def ana_stays
    Reservation.where(property: @ana.properties)
  end

  def booking(property, day, hour, status)
    starts_at = Time.zone.local(2026, 12, day, hour)
    property.bookings.create!(cleaner: @fabio, status: status, starts_at: starts_at, ends_at: starts_at + 2.hours)
  end

  def create_stay(arrival, check_in, departure, check_out)
    @studio.reservations.create!(check_in_at: Time.zone.local(2026, 12, arrival, check_in),
                                 check_out_at: Time.zone.local(2026, 12, departure, check_out))
  end
end
