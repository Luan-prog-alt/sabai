class FaqsController < ApplicationController
  def show
    authorize :faq, :show?
    @entries = Faq.for(current_user.role)
    @tickets = policy_scope(SupportTicket).recent_first.limit(100)
    render "support_tickets/index"
  end
end
