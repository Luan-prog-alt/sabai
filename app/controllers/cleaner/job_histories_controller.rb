module Cleaner
  class JobHistoriesController < ApplicationController
    STATUSES = %w[completed cancelled declined].freeze

    before_action -> { require_role!(:cleaner) }

    def show
      authorize Booking, :index?
      scope = policy_scope(Booking)
      @statuses = ["all", *STATUSES]
      @status = params[:status].presence_in(@statuses) || "all"
      @from = parse_date(params[:from])
      @to = parse_date(params[:to])
      @period_error = period_error

      jobs = @period_error ? [] : jobs_in_period(scope)
      completed = jobs.select(&:completed?)
      @completed_count = completed.size
      @total_earnings = completed.sum { |job| job.completed_at ? job.price : 0 }
      @jobs = @status == "all" ? jobs : jobs.select { |job| job.status == @status }
    end

    private

    def jobs_in_period(scope)
      scope.where(status: STATUSES).includes(:property, :latest_cleaning_start_request)
           .order(starts_at: :desc, id: :desc).select { |job| in_period?(job) }
    end

    def in_period?(job)
      completed_at = job.completed_at if job.completed?
      date = (completed_at || job.starts_at).to_date
      (@from.nil? || date >= @from) && (@to.nil? || date <= @to)
    end

    def parse_date(value)
      return unless value.is_a?(String) && value.match?(/\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z/)

      Date.iso8601(value)
    rescue Date::Error
      nil
    end

    def period_error
      if (params[:from].present? && @from.nil?) || (params[:to].present? && @to.nil?)
        t("cleaner.job_history.errors.invalid_date")
      elsif @from && @to && @from > @to
        t("cleaner.job_history.errors.from_after_to")
      end
    end
  end
end
