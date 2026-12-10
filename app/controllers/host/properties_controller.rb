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
        redirect_to host_properties_path, notice: "Property added.", status: :see_other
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
        redirect_to host_properties_path, notice: "Property updated.", status: :see_other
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
      redirect_to host_properties_path, notice: "Property removed.", status: :see_other
    rescue ActiveRecord::DeleteRestrictionError
      redirect_to host_properties_path, alert: "Properties with bookings cannot be removed.", status: :see_other
    end

    private

    def remove_photo
      if @property.remove_photo(params.expect(:remove_photo_id))
        redirect_to edit_host_property_path(@property), notice: "Photo removed.", status: :see_other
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
        :use_structured_address, :address_complement, *Property::STRUCTURED_ADDRESS_FIELDS, photo: []
      )
    end

    def assign_property_attributes
      attributes = property_params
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
