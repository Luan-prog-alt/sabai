module MetaTagsHelper
  def meta_product_name
    DEFAULT_META["meta_product_name"]
  end

  def meta_title
    return content_for(:meta_title) if content_for?(:meta_title)
    return content_for(:title) if content_for?(:title)

    DEFAULT_META["meta_title"]
  end

  def meta_description
    return content_for(:meta_description) if content_for?(:meta_description)

    DEFAULT_META["meta_description"]
  end

  def meta_url
    "#{meta_base_url}#{request.path}"
  end

  def meta_image
    source = content_for?(:meta_image) ? content_for(:meta_image) : DEFAULT_META["meta_image"]
    return source if source.start_with?("http://", "https://")

    asset_url = image_path(source)
    return asset_url if asset_url.start_with?("http://", "https://")

    "#{meta_base_url}#{asset_url}"
  end

  def meta_image_alt
    return content_for(:meta_image_alt) if content_for?(:meta_image_alt)

    DEFAULT_META["meta_image_alt"]
  end

  def meta_image_width
    DEFAULT_META["meta_image_width"]
  end

  def meta_image_height
    DEFAULT_META["meta_image_height"]
  end

  private

  def meta_base_url
    configured_meta_origin || request.base_url
  end

  def configured_meta_origin
    host = ENV["DOMAIN"].presence || ENV["APP_HOST"].presence
    return if host.blank?

    cleaned = host.chomp("/")
    return cleaned if cleaned.start_with?("http://", "https://")

    scheme = Rails.env.production? ? "https" : request.scheme
    "#{scheme}://#{cleaned}"
  end
end
