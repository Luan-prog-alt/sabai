module Host
  class PropertiesController < ApplicationController
    before_action :require_host
    before_action :set_property, only: %i[edit update destroy]

    def index
      @properties = policy_scope(Property).with_attached_photo.order(:name, :id)
    end

    def new
      @property = current_user.properties.build
      authorize @property, :create?
    end

    def create
      @property = current_user.properties.build
      authorize @property
      assign_property_attributes

      if @property.save(context: :host_registration)
        redirect_to host_properties_path, notice: t("host.properties.flashes.added"), status: :see_other
      else
        render :new, status: :unprocessable_entity
      end
    end

    def edit
      authorize @property, :update?
    end

    def update
      authorize @property
      return remove_photo if params[:remove_photo_id].present?

      saved = @property.with_lock do
        assign_property_attributes
        @property.save
      end

      if saved
        redirect_to host_properties_path, notice: t("host.properties.flashes.updated"), status: :see_other
      else
        render :edit, status: :unprocessable_entity
      end
    end

    def location_preview
      authorize preview_property, params[:id].present? ? :update? : :create?
      no_store
      address = Property.new(params.expect(property: [*Property::STRUCTURED_ADDRESS_FIELDS, :neighborhood]))
      return head :unprocessable_entity unless MapboxGeocoder.complete_address?(address)

      render json: MapboxGeocoder.map_for(address, exact: true) || {}
    end

    def destroy
      authorize @property
      @property.destroy!
      redirect_to host_properties_path, notice: t("host.properties.flashes.removed"), status: :see_other
    rescue ActiveRecord::DeleteRestrictionError
      redirect_to host_properties_path, alert: t("host.properties.flashes.cannot_remove_with_bookings"),
                                        status: :see_other
    end

    private

    def remove_photo
      if @property.remove_photo(params.expect(:remove_photo_id))
        redirect_to edit_host_property_path(@property), notice: t("host.properties.flashes.photo_removed"),
                                                        status: :see_other
      else
        render :edit, status: :unprocessable_entity
      end
    end

    def preview_property
      if params[:id].present?
        policy_scope(Property).find(params[:id])
      else
        current_user.properties.build
      end
    end

    def require_host
      require_role!(:host)
    end

    def property_params
      params.require(:property).permit(
        :name, :address, :neighborhood, :bedrooms, :bathrooms, :notes, :access_instructions, :virtual_tour_url,
        :use_structured_address, :address_complement, :check_in_time, :check_out_time, :cleaning_checklist,
        *Property::STRUCTURED_ADDRESS_FIELDS,
        photo: [], cleaning_duration: %i[hours minutes], cleaning_buffer: %i[hours minutes]
      )
    end

    def assign_property_attributes
      attributes = property_params
      normalize_operational_settings(attributes)
      uploads = Array(attributes.delete(:photo)).compact_blank
      unless uploads.all?(ActionDispatch::Http::UploadedFile)
        raise ActionController::BadRequest, "Only new photo uploads are accepted"
      end

      choice = attributes.delete(:use_structured_address)
      use_structured_address = choice.nil? ? attributes[:country_code].present? : choice
      @property.use_structured_address = @property.structured_address? || use_structured_address
      @property.assign_attributes(address_attributes(attributes, explicit_choice: !choice.nil?))
      @property.append_photos(uploads)
    end

    def normalize_operational_settings(attributes)
      { check_in_time: :check_in_minute, check_out_time: :check_out_minute }.each do |input, column|
        attributes[column] = clock_minutes(attributes.delete(input)) if attributes.key?(input)
      end
      { cleaning_duration: :cleaning_duration_minutes,
        cleaning_buffer: :cleaning_buffer_minutes }.each do |input, column|
        attributes[column] = duration_minutes(attributes.delete(input)) if attributes.key?(input)
      end
    end

    def clock_minutes(value)
      time = /\A([01][0-9]|2[0-3]):([0-5][0-9])\z/.match(value.to_s)
      time && ((time[1].to_i * 60) + time[2].to_i)
    end

    def duration_minutes(parts)
      hours = parts[:hours].to_s
      minutes = parts[:minutes].to_s
      return unless hours.match?(/\A[0-9]{1,8}\z/) && minutes.match?(/\A[0-9]{1,2}\z/) && minutes.to_i < 60

      total = (hours.to_i * 60) + minutes.to_i
      total if total <= 2_147_483_647
    end

    def address_attributes(attributes, explicit_choice:)
      return attributes.except(:address) if @property.use_structured_address?

      excluded = Property::STRUCTURED_ADDRESS_FIELDS + [:address_complement]
      excluded += %i[address neighborhood] if explicit_choice
      attributes.except(*excluded)
    end

    def set_property
      @property = policy_scope(Property).find(params[:id])
    end
  end
end
