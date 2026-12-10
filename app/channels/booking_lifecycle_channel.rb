class BookingLifecycleChannel < Turbo::StreamsChannel
  def subscribed
    expected = self.class.verified_stream_name(self.class.signed_stream_name([current_user, :booking_lifecycle]))
    if (current_user.host? || current_user.cleaner?) && verified_stream_name_from_params == expected
      stream_from expected
    else
      reject
    end
  end
end
