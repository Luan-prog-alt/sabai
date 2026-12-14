module Host
  # Mural de vagas: o host publica uma vaga e escolhe entre os candidatos.
  class JobPostsController < ApplicationController
    before_action :require_host
    before_action :set_job_post, only: %i[show checkout pay cancel hire]

    def index
      @job_posts = policy_scope(JobPost).includes(:property, :job_applications).order(starts_at: :desc)
    end

    def new
      @job_post = JobPost.new(property: host_properties.find_by(id: params[:property_id]))
      authorize @job_post
      @properties = host_properties
    end

    def create
      @job_post = JobPost.new(job_post_params.merge(property: host_properties.find_by(id: property_id),
                                                    status: :awaiting_payment))
      authorize @job_post

      if @job_post.save
        redirect_to checkout_host_job_post_path(@job_post), notice: "Job saved. Confirm the payment to publish it."
      else
        @properties = host_properties
        render :new, status: :unprocessable_entity
      end
    end

    def show
      authorize @job_post
      @applications = @job_post.job_applications.includes(:cleaner).ranked
    end

    def checkout
      authorize @job_post, :pay?
    end

    def pay
      authorize @job_post, :pay?
      @job_post.pay!
      redirect_to host_job_post_path(@job_post), notice: "Payment confirmed. The job is live: cleaners can apply now."
    rescue JobPost::NotOpen => e
      redirect_to host_job_post_path(@job_post), alert: e.message
    end

    def cancel
      authorize @job_post, :cancel?
      @job_post.cancel!
      redirect_to host_job_posts_path, notice: "Job cancelled."
    rescue JobPost::NotOpen => e
      redirect_to host_job_post_path(@job_post), alert: e.message
    end

    def hire
      authorize @job_post, :hire?
      application = @job_post.job_applications.find(params[:application_id])
      booking = @job_post.hire!(application)
      redirect_to host_booking_path(booking), notice: "Cleaner hired. The cleaning is confirmed."
    rescue JobPost::NotOpen, Booking::InvalidTransition => e
      redirect_to host_job_post_path(@job_post), alert: e.message
    rescue ActiveRecord::RecordInvalid => e
      redirect_to host_job_post_path(@job_post), alert: e.record.errors.full_messages.to_sentence
    end

    private

    def require_host
      require_role!(:host)
    end

    def set_job_post
      @job_post = policy_scope(JobPost).includes(:property).find(params[:id])
    end

    def host_properties
      policy_scope(Property).order(:name)
    end

    def property_id
      params.dig(:job_post, :property_id)
    end

    def job_post_params
      params.require(:job_post).permit(:starts_at, :ends_at, :suggested_price, :note)
    end
  end
end
