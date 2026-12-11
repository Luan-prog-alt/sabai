class FaqsController < ApplicationController
  def show
    authorize :faq, :show?
    @entries = Faq.for(current_user.role)
  end
end
