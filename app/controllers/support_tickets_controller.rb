# Os tickets de quem está logado. Tudo parte de policy_scope: ticket de outra pessoa é 404.
class SupportTicketsController < ApplicationController
  rate_limit to: 10, within: 1.minute, only: %i[create reply], by: -> { current_user.id }, with: -> { slow_down }
  before_action :require_host_or_cleaner
  before_action :set_ticket, only: %i[show reply close]

  def index
    authorize :faq, :show?
    @entries = Faq.for(current_user.role)
    @tickets = policy_scope(SupportTicket).recent_first.limit(100)
  end

  def show
    no_store
  end

  def new
    authorize SupportTicket, :create?
    @ticket = SupportTicket.new(booking: own_booking(params[:booking_id]))
    @bookings = own_bookings
  end

  def create
    authorize SupportTicket
    form = params.expect(support_ticket: %i[category subject body booking_id])
    @ticket = SupportTicket.open_for(current_user, category: form[:category], subject: form[:subject],
                                                   body: form[:body], booking: own_booking(form[:booking_id]))

    if @ticket.persisted?
      redirect_to support_ticket_path(@ticket), notice: "Ticket opened. The Sabai team will answer here.",
                                                status: :see_other
    else
      @bookings = own_bookings
      render :new, status: :unprocessable_entity
    end
  end

  def reply
    @ticket.reply!(author: current_user, body: params.expect(support_ticket_message: [:body])[:body])
    redirect_to support_ticket_path(@ticket), notice: "Message sent.", status: :see_other
  rescue ActiveRecord::RecordInvalid, SupportTicket::Closed => e
    redirect_to support_ticket_path(@ticket), alert: ticket_error(e), status: :see_other
  end

  def close
    @ticket.close!
    redirect_to support_ticket_path(@ticket), notice: "Ticket closed.", status: :see_other
  end

  private

  def require_host_or_cleaner
    return if current_user.host? || current_user.cleaner?

    redirect_to root_path, alert: "You are not authorized to access this page."
  end

  def set_ticket
    @ticket = policy_scope(SupportTicket).find(params[:id])
    authorize @ticket, :"#{action_name}?"
  end

  # Só bookings do próprio usuário entram num ticket; um id de outra pessoa é ignorado.
  def own_booking(id)
    policy_scope(Booking).find_by(id: id) if id.present?
  end

  def own_bookings
    policy_scope(Booking).includes(:property).order(starts_at: :desc).limit(50)
  end

  def ticket_error(error)
    error.is_a?(ActiveRecord::RecordInvalid) ? error.record.errors.map(&:message).first : error.message
  end

  def slow_down
    redirect_back_or_to support_tickets_path, alert: "You are sending too fast. Try again in a minute.",
                                              status: :see_other
  end
end
