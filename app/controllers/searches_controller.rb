class SearchesController < ApplicationController
  def show
    authorize :search, :show?
    no_store
    @search = Search.new(current_user, params[:q])
  end
end
