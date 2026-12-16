module Cleaner
  class AvailabilitiesController < ApplicationController
    include ProfilePage

    before_action :require_cleaner

    def edit
      authorize Availability, :manage?
      redirect_to edit_cleaner_profile_path(anchor: "availability")
    end

    def update
      authorize Availability, :manage?
      submitted = availability_params
      save_availabilities!(submitted)
      redirect_to edit_cleaner_profile_path, notice: t("cleaner.availability.updated_flash")
    rescue ActiveRecord::RecordInvalid => e
      render_invalid_availabilities(submitted, e.record)
    end

    private

    def save_availabilities!(submitted)
      Availability.transaction do
        current_user.availabilities.destroy_all
        submitted.each do |wday, attributes|
          next unless attributes[:enabled]

          create_availability!(wday, attributes)
        end
      end
    end

    def create_availability!(wday, attributes)
      current_user.availabilities.create!(
        wday: wday,
        starts_at: attributes[:starts_at],
        ends_at: attributes[:ends_at]
      )
    end

    def render_invalid_availabilities(submitted, invalid_record)
      values = submitted.to_h do |wday, attributes|
        row = Availability.new(wday: wday, starts_at: attributes[:starts_at], ends_at: attributes[:ends_at])
        [wday, attributes[:enabled] ? row : nil]
      end
      @availability_errors = invalid_record.errors.full_messages
      @user = current_user
      authorize @user, :update_profile?
      load_profile_page(availability_values: values)
      render "cleaner/profiles/edit", status: :unprocessable_entity
    end

    def require_cleaner
      require_role!(:cleaner)
    end

    def availability_params
      (0..6).to_h do |wday|
        values = params.dig(:availabilities, wday.to_s) || {}
        [wday, {
          enabled: values["enabled"] == "1",
          starts_at: values["starts_at"],
          ends_at: values["ends_at"]
        }]
      end
    end
  end
end
