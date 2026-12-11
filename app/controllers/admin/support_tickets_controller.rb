module Admin
  # A fila de tickets da plataforma. O admin responde e encerra, sempre como equipe Sabai.
  class SupportTicketsController < BaseController
    before_action :set_ticket, only: %i[show reply close]

    def index
      @status = params[:status].presence_in(SupportTicket.statuses.keys)
      @tickets = policy_scope(SupportTicket).includes(:user).recent_first.limit(200)
      @tickets = @tickets.where(status: @status) if @status
    end

    def show
      no_store
    end

    def reply
      @ticket.reply!(author: current_user, body: params.expect(support_ticket_message: [:body])[:body])
      redirect_to admin_support_ticket_path(@ticket), notice: "Answer sent.", status: :see_other
    rescue ActiveRecord::RecordInvalid => e
      redirect_to admin_support_ticket_path(@ticket), alert: e.record.errors.map(&:message).first, status: :see_other
    rescue SupportTicket::Closed => e
      redirect_to admin_support_ticket_path(@ticket), alert: e.message, status: :see_other
    end

    def close
      @ticket.close!
      redirect_to admin_support_ticket_path(@ticket), notice: "Ticket closed.", status: :see_other
    end

    private

    def set_ticket
      @ticket = policy_scope(SupportTicket).find(params[:id])
      authorize @ticket, :"#{action_name}?"
    end
  end
end
