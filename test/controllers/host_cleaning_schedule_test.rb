require "test_helper"
require_relative "../support/booking_test_helpers"

class HostCleaningScheduleTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "schedule-picker@example.test")
    @property = create_property(@host)
    @date = ScheduleClock.today + 3
    sign_in @host
  end

  test "uses one date and searches the canonical booking period" do
    cleaner = create_user(:cleaner, "schedule-picker-cleaner@example.test", price_per_cleaning: 120)
    create_availability(cleaner, @date.wday)

    get new_host_property_booking_path(@property), params: {
      cleaning_date: @date, start_time: "10:15", end_time: "12:15"
    }

    assert_response :success
    assert_select "section > form.sabai-find-filters input[type=date]", count: 1
    assert_select "input[type=date][name=cleaning_date][value=?]", @date.to_s
    assert_select "input[name='booking[starts_at]'][value=?]", "#{@date}T10:15"
    assert_select "input[name='booking[ends_at]'][value=?]", "#{@date}T12:15"
    assert_select ".sabai-cleaner-radio", count: 1
  end

  test "distinguishes invalid ranges from an empty search" do
    get new_host_property_booking_path(@property), params: {
      cleaning_date: @date, start_time: "14:00", end_time: "13:00"
    }
    assert_response :success
    assert_select ".sabai-find-comparison [role=alert]", text: /future start/
    assert_select "aside #cleaning-request", count: 0

    get new_host_property_booking_path(@property), params: {
      cleaning_date: @date, start_time: "13:00", end_time: "14:00"
    }
    assert_select ".sabai-find-comparison p", text: /No cleaners are available/
    assert_select ".sabai-find-comparison [role=alert]", count: 0
  end

  test "switching properties preserves the period without reusing results" do
    other = create_property(@host, name: "Other property")
    cleaner = create_user(:cleaner, "switch-cleaner@example.test", price_per_cleaning: 120)
    create_availability(cleaner, @date.wday)
    get new_host_property_booking_path(@property), params: {
      search_property_id: other.id, cleaning_date: @date, start_time: "11:00", end_time: "13:00"
    }
    follow_redirect!

    assert_select "#search_property_id option[selected][value=?]", other.id.to_s
    assert_select "input[name=start_time][value='11:00']"
    assert_select ".sabai-cleaner-radio", count: 0
    assert_select "aside #cleaning-request", count: 0
  end

  test "picker month marks turnovers and uses the configured duration within the safe window" do
    @property.update!(cleaning_duration_minutes: 90, cleaning_buffer_minutes: 30)
    day = @date.in_time_zone
    @property.reservations.create!(check_in_at: day - 1.day, check_out_at: day + 11.hours)
    @property.reservations.create!(check_in_at: day + 15.hours, check_out_at: day + 2.days)
    params = { calendar_date: @date }
    headers = { "Turbo-Frame" => "cleaning-date-calendar" }
    get new_host_property_booking_path(@property), params: params, headers: headers

    assert_response :success
    assert_select "turbo-frame#cleaning-date-calendar button[data-day=?].has-event", @date.to_s do |buttons|
      event = JSON.parse(buttons.sole["data-event"])
      assert_equal ["11:00", "12:30"], event["suggestion"]
      assert_match(/14:30/, event["windows"].sole.last)
    end
    assert_select "template[data-schedule-details=?]", @date.to_s

    get host_calendar_path(date: @date, property_id: @property.id)
    path = new_host_property_booking_path(@property, starts_at: "#{@date}T11:00", ends_at: "#{@date}T12:30")
    assert_select "#calendar-day a[href=?]", path, text: "Find cleaners"
  end

  test "a turnover conflict is marked without supplying an unsafe suggestion or blocking the search" do
    day = @date.in_time_zone
    @property.reservations.create!(check_in_at: day - 1.day, check_out_at: day + 13.hours)
    @property.reservations.create!(check_in_at: day + 15.hours, check_out_at: day + 2.days)

    get new_host_property_booking_path(@property), params: {
      cleaning_date: @date, start_time: "13:00", end_time: "15:00"
    }

    assert_response :success
    assert_select "turbo-frame#cleaning-date-calendar button[data-day=?].has-conflict", @date.to_s do |buttons|
      assert_nil JSON.parse(buttons.sole["data-event"])["suggestion"]
    end
    assert_select ".sabai-find-comparison p", text: /No cleaners are available/
    assert_select ".sabai-find-comparison [role=alert]", count: 0
  end

  test "date limits use Brasilia even around midnight UTC" do
    previous_zone = Rails.configuration.x.schedule_time_zone
    previous_limit = Rails.configuration.x.schedule_max_advance
    Rails.configuration.x.schedule_time_zone = "Brasilia"
    Rails.configuration.x.schedule_max_advance = 12.months
    travel_to Time.utc(2030, 1, 2, 1) do
      get new_host_property_booking_path(@property)
      assert_response :success
      assert_select "input[name=cleaning_date][min='2030-01-01'][max='2031-01-01']"

      get new_host_property_booking_path(@property), params: {
        cleaning_date: "2031-01-02", start_time: "10:00", end_time: "11:00"
      }
      assert_select ".sabai-find-comparison [role=alert]"
    end
  ensure
    Rails.configuration.x.schedule_time_zone = previous_zone
    Rails.configuration.x.schedule_max_advance = previous_limit
  end
end
