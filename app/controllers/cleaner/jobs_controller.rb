module Cleaner
  # Mural de vagas: o cleaner procura vagas abertas e se candidata.
  class JobsController < ApplicationController
    before_action :require_cleaner
    before_action :set_job, only: %i[show apply withdraw]

    def index
      @applications = current_user.job_applications.index_by(&:job_post_id)
      jobs = policy_scope(JobPost).includes(:property).order(:starts_at).to_a
      @browse_without_availability = current_user.active? && !current_user.cleaner_profile_complete?
      open_jobs = jobs.select do |job|
        job.accepting_applications? && (@browse_without_availability || applied?(job) || job.fits?(current_user))
      end
      @open_jobs = JobPost.nearest_first(open_jobs, current_user)
      @closed_jobs = (jobs - @open_jobs).select { |job| applied?(job) }.reverse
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

    def applied?(job)
      @applications.key?(job.id)
    end

    def application_params
      params.require(:job_application).permit(:proposed_price, :message).to_h.symbolize_keys
    end
  end
end
