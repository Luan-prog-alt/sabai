class BookingMessagesController < ApplicationController
  rate_limit to: 20, within: 1.minute, by: -> { current_user.id }, with: -> { slow_down }
  before_action :set_booking

  def create
    authorize @booking, :send_message?
    message = @booking.messages.build(sender: current_user, body: params.expect(message: [:body])[:body])

    if message.save
      redirect_to conversation_path, status: :see_other
    else
      redirect_to conversation_path, alert: message.errors.map(&:message).first, status: :see_other
    end
  end

  private

  # Fora do escopo do usuário o booking não existe: 404, sem confirmar que a conversa existe.
  def set_booking
    @booking = policy_scope(Booking).find(params[:booking_id])
  end

  def conversation_path
    if current_user.host?
      host_booking_path(@booking, anchor: "messages")
    else
      cleaner_booking_path(@booking, anchor: "messages")
    end
  end

  def slow_down
    redirect_back_or_to root_path, alert: "You are sending messages too fast. Try again in a minute.",
                                   status: :see_other
  end
end
