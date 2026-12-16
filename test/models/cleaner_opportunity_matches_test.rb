require "test_helper"
require_relative "../support/job_board_test_helpers"
require_relative "../support/area_test_helpers"

class CleanerOpportunityMatchesTest < ActiveSupport::TestCase
  include JobBoardTestHelpers
  include AreaTestHelpers

  setup do
    travel_to Time.utc(2027, 2, 1, 7)
    setup_job_board
    @matcher = CleanerOpportunityMatches.new(@cleaner)
  end

  test "matches the full posted window and required duration between confirmed commitments" do
    @property.update!(cleaning_duration_minutes: 105)
    create_job_post
    booking(0, 2).accept!
    in_progress = booking(5, 7)
    in_progress.accept!
    in_progress.update_column(:status, :in_progress)

    first = job_at(2, 4)
    second = job_at(3, 5)
    job_at(2, 3)
    job_at(4, 6)
    job_at(6, 8)
    next_day = @starts_at.tomorrow
    create_job_post(starts_at: next_day, ends_at: next_day + 2.hours)

    matches = @matcher.call
    assert_equal [first.id, second.id], matches.map(&:job_post_id)
    assert_equal 105, matches.first.required_duration_minutes
    assert_equal [first.starts_at, second.ends_at], [matches.first.gap_starts_at, matches.first.gap_ends_at]
    assert_equal [first.id], @matcher.call(range: first.starts_at...first.ends_at).map(&:job_post_id)
  end

  test "flags only the cleaner's pending requests that overlap the job itself" do
    booking(0, 1)
    overlapping = booking(2, 3)
    booking(2, 3, cleaner: @rival)
    job = job_at(1, 3, suggested_price: 125)
    later = job_at(4, 6)

    first, second = @matcher.call
    assert_equal [job.id, later.id], [first.job_post_id, second.job_post_id]
    assert_equal [job.starts_at, job.ends_at, "Downtown", 125],
                 [first.starts_at, first.ends_at, first.neighborhood, first.suggested_price]
    assert_equal [overlapping.id], first.pending_request_ids
    assert_empty second.pending_request_ids
  end

  test "returns only open future jobs the cleaner can still apply to" do
    available = create_job_post
    apply_to(available, @rival, 100)
    withdrawn = create_job_post
    apply_to(withdrawn, @cleaner, 100).withdraw!
    apply_to(create_job_post, @cleaner, 100)
    apply_to(create_job_post, @cleaner, 100).reject!(notify: false)
    cancelled = create_job_post
    apply_to(cancelled, @cleaner, 100)
    cancelled.cancel!(notify: false)
    create_job_post(status: :awaiting_payment)
    filled = create_job_post(property: create_property(@host))
    filled.hire!(apply_to(filled, @rival, 100))

    assert_equal [available.id, withdrawn.id], @matcher.call.map(&:job_post_id)
    travel_to @starts_at
    assert_empty @matcher.call
  end

  test "enforces profile and apply authorization" do
    create_job_post
    assert_empty CleanerOpportunityMatches.new(@host).call

    @cleaner.update!(price_per_cleaning: 0)
    assert_empty @matcher.call
    @cleaner.update!(price_per_cleaning: 120, active: false)
    assert_empty @matcher.call
  end

  test "matches declared legacy neighborhoods and reuses the Job Board distance filter" do
    @cleaner.update!(neighborhoods: "Downtown, ITÁUNA")
    place(@cleaner, LEBLON)
    place(@property, LEBLON)
    near = create_job_post
    far_property = place(create_property(@host, neighborhood: "Itaúna"), COPACABANA)
    far = create_job_post(property: far_property)
    unknown_distance = create_job_post(property: create_property(@host, neighborhood: "itauna"))
    create_job_post(property: create_property(@host, neighborhood: "Unserved"))

    assert_equal [near.id, far.id, unknown_distance.id], @matcher.call.map(&:job_post_id)
    assert_equal [near.id], @matcher.call(max_distance: 0).map(&:job_post_id)
  end

  test "uses configured structured areas and rejects same-name neighborhoods in another city" do
    location = { country_code: "BR", state: "RJ", city: "Saquarema", neighborhood: "Centro" }
    area = GeographicArea.resolve!(**location)
    @cleaner.service_areas << area
    address = location.merge(postal_code: "01234-000", street: "Rua de Teste", street_number: "12")
    matching = create_job_post(property: create_property(@host, **address, geographic_area: area))
    unlinked = create_job_post(property: create_property(@host, **address, neighborhood: "CENTRÔ"))
    create_job_post(property: create_property(@host, **address, city: "Maricá"))
    create_job_post(property: create_property(@host, neighborhood: "Centro"))

    candidates = @matcher.call
    assert_equal [matching.id, unlinked.id], candidates.map(&:job_post_id)
    assert_equal area.id, candidates.first.geographic_area_id
  end

  private

  def job_at(start_offset, end_offset, **attributes)
    create_job_post(starts_at: @starts_at + start_offset.hours, ends_at: @starts_at + end_offset.hours, **attributes)
  end

  def booking(start_offset, end_offset, cleaner: @cleaner)
    request_booking(host: @host, cleaner: cleaner, property: @property,
                    starts_at: @starts_at + start_offset.hours, ends_at: @starts_at + end_offset.hours)
  end
end
