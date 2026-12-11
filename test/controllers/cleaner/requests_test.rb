require "test_helper"
require_relative "../../support/job_board_test_helpers"

class CleanerRequestsTest < ActionDispatch::IntegrationTest
  include JobBoardTestHelpers

  setup { setup_job_board }

  test "filters direct requests and only offers accept and decline for pending bookings" do
    pending = request_at(@starts_at)
    accepted = request_at(@starts_at + 1.hour).accept!
    declined = request_at(@starts_at + 2.hours).decline!
    cancelled = request_at(@starts_at + 3.hours)
    cancelled.cancel!
    other_cleaner = request_at(@starts_at, cleaner: @rival)
    job_post = create_job_post(starts_at: @starts_at + 4.hours, ends_at: @starts_at + 5.hours)
    job_board_booking = job_post.hire!(apply_to(job_post, @cleaner, 100))
    sign_in @cleaner

    get cleaner_requests_path
    assert_response :success
    assert_select ".sabai-sidebar a[aria-current=page][href=?]", cleaner_requests_path, text: /Requests/
    assert_select ".cleaner-request-filters a[aria-current=page]", text: "Pending (1)"
    assert_requests pending
    assert_select ".cleaner-request-card h2", @property.name
    assert_select ".cleaner-request-facts", text: /Downtown.*Host: Helena Host/m
    assert_select ".cleaner-request-facts time[datetime=?]", pending.starts_at.iso8601
    assert_select ".cleaner-request-facts time[datetime=?]", pending.ends_at.iso8601
    assert_select ".cleaner-request-summary strong", "$95.00"
    assert_select "form[action=?] button", accept_cleaner_booking_path(pending), text: "Accept"
    assert_select "form[action=?] button", decline_cleaner_booking_path(pending), text: "Decline"
    assert_not_includes response.body, @property.address
    assert_not_includes response.body, @property.access_instructions

    get cleaner_requests_path(status: "accepted")
    assert_requests accepted
    assert_select ".cleaner-request-actions form", count: 0

    get cleaner_requests_path(status: "declined")
    assert_requests declined
    assert_select ".cleaner-request-actions form", count: 0

    get cleaner_requests_path(status: "all")
    assert_requests pending, accepted, declined, cancelled
    assert_select "main a[href=?]", cleaner_booking_path(other_cleaner), count: 0
    assert_select "main a[href=?]", cleaner_booking_path(job_board_booking), count: 0

    get cleaner_requests_path(status: ["accepted"])
    assert_requests pending
  end

  test "requires a signed-in cleaner" do
    get cleaner_requests_path
    assert_redirected_to new_user_session_path

    sign_in @host
    get cleaner_requests_path
    assert_redirected_to root_path
  end

  private

  def request_at(starts_at, cleaner: @cleaner)
    request_booking(host: @host, cleaner: cleaner, property: @property,
                    starts_at: starts_at, ends_at: starts_at + 1.hour)
  end

  def assert_requests(*bookings)
    assert_select ".cleaner-request-card", count: bookings.size
    bookings.each do |booking|
      assert_select ".cleaner-request-card a[href=?]", cleaner_booking_path(booking), text: "View details"
    end
  end
end
