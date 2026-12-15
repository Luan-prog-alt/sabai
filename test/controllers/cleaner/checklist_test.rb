require "test_helper"
require_relative "../../support/booking_test_helpers"

class CleanerChecklistTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "checklist-host@example.test")
    @cleaner = create_user(:cleaner, "checklist-cleaner@example.test", price_per_cleaning: 145)
    @property = create_property(@host, cleaning_checklist: "Kitchen\nBathroom")
    @start = Time.zone.local(2030, 1, 8, 10)
    create_availability(@cleaner, @start.wday)
    @booking = Booking.request!(host: @host, cleaner: @cleaner, property: @property,
                                attributes: { starts_at: @start, ends_at: @start + 1.hour })
    @booking.accept!
    start_on_scheduled_day(@booking)
    sign_in @cleaner
  end

  test "marking a task updates the checklist and the footer in place" do
    first, second = @booking.tasks.order(:id)

    travel_to(@start + 10.minutes) do
      patch complete_task_cleaner_booking_path(@booking, task_id: first.id), as: :turbo_stream
    end

    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert first.reload.done?
    assert_select "turbo-stream[action=replace][target=?]", dom_id(@booking, :checklist)
    assert_select "turbo-stream[action=replace][target=?]", dom_id(@booking, :completion) do
      assert_select "span", text: /1 checklist item left/
    end
    assert_select "form[action=?]", complete_task_cleaner_booking_path(@booking, task_id: second.id)
    assert_select "form[action=?]", complete_task_cleaner_booking_path(@booking, task_id: first.id), count: 0
  end

  test "the last task brings the complete button and finishing shows the amount earned" do
    travel_to(@start + 10.minutes) do
      @booking.tasks.each do |task|
        patch complete_task_cleaner_booking_path(@booking, task_id: task.id), as: :turbo_stream
      end
      assert_select "form[action=?]", complete_cleaner_booking_path(@booking)

      patch complete_cleaner_booking_path(@booking)
      follow_redirect!
    end

    assert @booking.reload.completed?
    assert_select "##{dom_id(@booking, :completion)} [role=status]", text: /You earned \$145\.00/
  end

  test "without Turbo the task still redirects back to the booking" do
    task = @booking.tasks.first

    travel_to(@start + 10.minutes) do
      patch complete_task_cleaner_booking_path(@booking, task_id: task.id)
    end

    assert_redirected_to cleaner_booking_path(@booking)
    assert task.reload.done?
  end

  test "another cleaner cannot mark a task" do
    other = create_user(:cleaner, "checklist-other@example.test")
    sign_in other

    travel_to(@start + 10.minutes) do
      patch complete_task_cleaner_booking_path(@booking, task_id: @booking.tasks.first.id), as: :turbo_stream
    end

    assert_not @booking.tasks.first.reload.done?
    assert_response :not_found
  end
end
