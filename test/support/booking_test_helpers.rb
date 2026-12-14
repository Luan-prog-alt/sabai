module BookingTestHelpers
  def create_user(role, email, **attributes)
    attributes = { price_per_cleaning: 100, neighborhoods: "Downtown" }.merge(attributes) if role == :cleaner
    User.create!(
      {
        role: role,
        email: email,
        password: "password",
        name: email.split("@").first
      }.merge(attributes)
    )
  end

  def create_property(user, name: "Apartment", **attributes)
    Property.create!(
      {
        user: user,
        name: name,
        address: "100 Main Street",
        neighborhood: "Downtown",
        bedrooms: 2,
        bathrooms: 1
      }.merge(attributes)
    )
  end

  def create_availability(user, wday)
    Availability.create!(
      user: user,
      wday: wday,
      starts_at: Time.zone.parse("08:00"),
      ends_at: Time.zone.parse("18:00")
    )
  end

  def request_booking(host:, cleaner:, property:, starts_at:, ends_at:)
    Booking.request!(
      host: host,
      cleaner: cleaner,
      property: property,
      attributes: { starts_at: starts_at, ends_at: ends_at }
    )
  end

  # A limpeza só começa no dia marcado: o teste vai até esse dia para iniciar.
  def start_on_scheduled_day(booking)
    travel_to(booking.starts_at) { booking.start! }
    booking
  end

  def create_booking_from_host
    find_cleaner_for_host
    submit_booking_request
  end

  def find_cleaner_for_host
    sign_in @host
    get new_host_property_booking_path(@property), params: {
      starts_at: @starts_at.iso8601,
      ends_at: @ends_at.iso8601
    }
    assert_response :success
    assert_select "input[name='booking[cleaner_id]'][value='#{@cleaner.id}']"
  end

  def submit_booking_request
    post host_property_bookings_path(@property), params: booking_request_params
    verify_booking_request
  end

  def booking_request_params
    {
      booking: {
        cleaner_id: @cleaner.id,
        starts_at: @starts_at.iso8601,
        ends_at: @ends_at.iso8601,
        note: "Please fold the towels."
      }
    }
  end

  def verify_booking_request
    booking = Booking.order(:id).last
    assert_redirected_to host_booking_path(booking)
    assert booking.pending?
    assert_equal 150, booking.price
    booking
  end

  def assert_private_until_accepted(booking)
    sign_out @host
    sign_in @cleaner
    get cleaner_booking_path(booking)
    assert_response :success
    assert_not_includes response.body, "100 Main Street"
    assert_not_includes response.body, "Keypad code: 1234"
  end

  def accept_booking(booking)
    patch accept_cleaner_booking_path(booking)
    assert_redirected_to cleaner_booking_path(booking)
    get cleaner_booking_path(booking)
    assert_includes response.body, "100 Main Street"
    assert_includes response.body, "Keypad code: 1234"
  end

  def complete_booking_as_cleaner(booking)
    travel_to(booking.starts_at) { patch start_cleaner_booking_path(booking) }
    booking.tasks.each do |task|
      patch complete_task_cleaner_booking_path(booking, task_id: task.id)
    end
    patch complete_cleaner_booking_path(booking)
    assert booking.reload.completed?
  end
end
