# Guarda o ponto aproximado do bairro de um imóvel ou de um cleaner para calcular distância.
# O ponto é o do bairro, nunca o do endereço: a distância pode aparecer antes do aceite.
module AreaLocated
  extend ActiveSupport::Concern

  included do
    # Atributo de onde sai o nome do bairro. Com vários separados por vírgula, vale o primeiro.
    class_attribute :area_source
    before_save :locate_area, if: :area_needs_locating?
  end

  def area_name
    self[area_source].to_s.split(",").first&.strip.presence
  end

  def area_point
    [area_latitude, area_longitude] if area_latitude && area_longitude
  end

  # Km inteiros entre os dois bairros, arredondados de propósito. nil se faltar um ponto.
  def distance_km_to(other)
    Area.distance_km(area_point, other&.area_point)&.round
  end

  private

  # Quem grava as coordenadas à mão (seeds) não passa pela busca no mapa.
  def area_needs_locating?
    will_save_change_to_attribute?(area_source) &&
      !will_save_change_to_area_latitude? && !will_save_change_to_area_longitude?
  end

  def locate_area
    self.area_latitude, self.area_longitude = Area.locate(area_name)
  end
end
