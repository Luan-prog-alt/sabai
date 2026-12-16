module LocaleHelper
  def available_locales
    I18n.available_locales
  end

  def current_locale
    I18n.locale
  end

  def locale_label(locale = I18n.locale)
    I18n.t("locale.names.#{locale}", default: locale.to_s)
  end

  def locale_short_label(locale = I18n.locale)
    I18n.t("locale.short.#{locale}", default: locale.to_s.upcase)
  end

  def locale_return_path
    return request.fullpath if request.query_parameters.values.none?(Hash)

    query = request.query_parameters.reject { |_, value| value.is_a?(Hash) }.to_query
    query.present? ? "#{request.path}?#{query}" : request.path
  end
end
