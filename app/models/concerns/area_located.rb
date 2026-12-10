# Pontos aproximados com procedência para a distância. Mapas consultados nunca alimentam estas colunas.
module AreaLocated
  extend ActiveSupport::Concern

  DEMO_SOURCE = "demo_seed".freeze

  included do
    class_attribute :area_source
    before_save :invalidate_area_point, if: :area_context_changed?
  end

  def area_name
    self[area_source].to_s.split(",").first&.strip.presence
  end

  def area_point
    [area_latitude, area_longitude] if area_coordinate_source == DEMO_SOURCE && area_latitude && area_longitude
  end

  # Km inteiros entre os dois bairros, arredondados de propósito. nil se faltar um ponto.
  def distance_km_to(other)
    Area.distance_km(area_point, other&.area_point)&.round
  end

  private

  def area_context_changed?
    attribute_in_database(area_source).to_s.split(",").first&.strip.presence != area_name
  end

  def invalidate_area_point
    return if area_point && (will_save_change_to_area_coordinate_source? ||
                            will_save_change_to_area_latitude? || will_save_change_to_area_longitude?)

    self.area_latitude = self.area_longitude = self.area_coordinate_source = nil
  end
end
