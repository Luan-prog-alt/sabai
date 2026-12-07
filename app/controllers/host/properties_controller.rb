module Host
  class PropertiesController < ApplicationController
    before_action :require_host
    before_action :set_property, only: %i[edit update destroy]

    def index
      @properties = policy_scope(Property).order(:name)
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
      authorize @property
    end

    def update
      authorize @property

      if @property.update(property_params)
        redirect_to host_properties_path, notice: "Property updated."
      else
        render :edit, status: :unprocessable_entity
      end
    end

    def destroy
      authorize @property
      @property.destroy!
      redirect_to host_properties_path, notice: "Property removed."
    rescue ActiveRecord::DeleteRestrictionError
      redirect_to host_properties_path, alert: "Properties with bookings cannot be removed."
    end

    private

    def require_host
      require_role!(:host)
    end

    def property_params
      params.require(:property).permit(
        :name, :address, :neighborhood, :bedrooms, :bathrooms, :notes, :access_instructions
      )
    end

    def set_property
      @property = policy_scope(Property).find(params[:id])
    end
  end
end
