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
end
