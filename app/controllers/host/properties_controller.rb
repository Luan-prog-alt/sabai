module Host
  class PropertiesController < ApplicationController
    before_action :require_host
    before_action :set_property, only: %i[edit update destroy]

    def index
      @properties = policy_scope(Property).with_attached_photo.order(:name)
    end

    def new
      @property = current_user.properties.build
      authorize @property, :create?
    end

    def create
      @property = current_user.properties.build(property_params)
      authorize @property

      if @property.save
        redirect_to host_properties_path, notice: "Property added."
      else
        render :new, status: :unprocessable_entity
      end
    end

    def edit
      authorize @property, :update?
    end

    def update
      authorize @property

      if @property.update(property_params)
        redirect_to host_properties_path, notice: "Property updated.", status: :see_other
      else
        render :edit, status: :unprocessable_entity
      end
    end

    def destroy
      authorize @property
      @property.destroy!
      redirect_to host_properties_path, notice: "Property removed.", status: :see_other
    rescue ActiveRecord::DeleteRestrictionError
      redirect_to host_properties_path, alert: "Properties with bookings cannot be removed.", status: :see_other
    end

    private

    def require_host
      require_role!(:host)
    end

    def property_params
      params.require(:property).permit(
        :name, :address, :neighborhood, :bedrooms, :bathrooms, :notes, :access_instructions, :photo
      ).tap do |attributes|
        # Only accept a fresh upload, never a signed blob ID supplied by the client.
        attributes.delete(:photo) unless attributes[:photo].is_a?(ActionDispatch::Http::UploadedFile)
      end
    end

    def set_property
      @property = policy_scope(Property).find(params[:id])
    end
  end
end
