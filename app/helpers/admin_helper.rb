module AdminHelper
  # Uma área do admin só ganha link no menu quando o controller dela já existe.
  def admin_area_ready?(name)
    "Admin::#{name.to_s.camelize}Controller".safe_constantize.present?
  end
end
