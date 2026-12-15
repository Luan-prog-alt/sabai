module Cleaner
  # Mural de vagas: o cleaner procura vagas abertas e se candidata.
  class JobsController < ApplicationController
    before_action :require_cleaner
    before_action :set_job, only: %i[show apply withdraw]

    def index
      @applications = current_user.job_applications.index_by(&:job_post_id)
      jobs = policy_scope(JobPost).includes(:property).order(:starts_at).to_a
      @browse_without_availability = current_user.active? && !current_user.cleaner_profile_complete?
      open_jobs, closed_jobs = jobs.partition(&:accepting_applications?)
      @job_search = CleanerJobSearch.new(
        cleaner: current_user, applications: @applications,
        browse_without_availability: @browse_without_availability, params: filter_params
      )
      @open_jobs = @job_search.call(open_jobs)
      @closed_jobs = closed_jobs.select { |job| @applications.key?(job.id) }.reverse
      render_jobs_map if request.format.json?
    end

    def show
      authorize @job
      @application = @job.job_applications.find_by(cleaner: current_user)
      @estimate = PayoutEstimate.new(
        price: @application&.proposed_price || @job.suggested_price, plan: current_user.payout_plan
      )
    end

    def apply
      authorize @job, :apply?
      JobApplication.submit!(job_post: @job, cleaner: current_user, **application_params)
      redirect_to cleaner_job_path(@job), notice: "Application sent. The host will choose a cleaner."
    rescue ActiveRecord::RecordInvalid => e
      redirect_to cleaner_job_path(@job), alert: e.record.errors.full_messages.to_sentence
    end

    def withdraw
      authorize @job, :withdraw?
      @job.job_applications.find_by!(cleaner: current_user).withdraw!
      redirect_to cleaner_job_path(@job), notice: "Application withdrawn."
    rescue JobApplication::NotPending => e
      redirect_to cleaner_job_path(@job), alert: e.message
    end

    private

    # Só o bairro de cada vaga: o endereço do imóvel fica fora do mapa.
    def render_jobs_map
      no_store
      render json: MapPins.open_jobs(@open_jobs, cleaner: current_user) { |job| helpers.job_public_title(job) }
    end

    def require_cleaner
      require_role!(:cleaner)
    end

    def set_job
      @job = policy_scope(JobPost).includes(:property).find(params[:id])
    end

    def filter_params
      params.permit(:max_distance, :min_price, :cleaning_date, :application_status, :sort)
    end

    def application_params
      params.require(:job_application).permit(:proposed_price, :message).to_h.symbolize_keys
    end
  end
end
