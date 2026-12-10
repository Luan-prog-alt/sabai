module Area
  EARTH_RADIUS_KM = 6371.0

  # Distância em linha reta (haversine), em km. nil se faltar um dos pontos.
  def self.distance_km(from, to)
    return unless from && to

    lat1, lon1, lat2, lon2 = [*from, *to].map { |degrees| degrees * Math::PI / 180 }
    half_chord = (Math.sin((lat2 - lat1) / 2)**2) + (Math.cos(lat1) * Math.cos(lat2) * (Math.sin((lon2 - lon1) / 2)**2))
    2 * EARTH_RADIUS_KM * Math.asin(Math.sqrt(half_chord))
  end
end
