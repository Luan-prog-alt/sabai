require "net/http"

module KuulaTour
  SHARE_PATH = %r{\A/share/(?:[A-Za-z0-9]+|(?:[A-Za-z0-9]+/)?collection/[A-Za-z0-9]+)\z}
  COVER_PATH = %r{\A/shareimg/(?:[A-Za-z0-9_-]+/)+[A-Za-z0-9_-]+\.(?:jpe?g|png|webp)\z}i
  MAX_PREVIEW_BYTES = 128.kilobytes

  def self.share_uri(url)
    uri = URI.parse(url.to_s)
    return unless uri.is_a?(URI::HTTPS) && %w[kuula.co www.kuula.co].include?(uri.host&.downcase)
    return if uri.userinfo || uri.port != 443 || uri.fragment || !SHARE_PATH.match?(uri.path)
    return if uri.path == "/share/collection"
    return if uri.query && URI.decode_www_form(uri.query).flatten.any? { |part| part.match?(/[[:cntrl:]<>]/) }

    uri
  rescue URI::InvalidURIError, ArgumentError
    nil
  end

  def self.cover_url(share_uri)
    Rails.cache.fetch(["kuula-cover", share_uri.path], expires_in: 1.day, skip_nil: true) do
      cover = Nokogiri::HTML(cover_metadata(share_uri.path)).at_css('meta[property="og:image"]')&.[]("content")
      uri = URI.parse(cover.to_s)
      cover if uri.is_a?(URI::HTTPS) && uri.host == "kuula.co" &&
               uri.port == 443 && !uri.userinfo && COVER_PATH.match?(uri.path)
    end
  rescue StandardError
    # Preview metadata is optional and must not prevent the tour from rendering.
    nil
  end

  def self.cover_metadata(path)
    url = URI::HTTPS.build(host: "kuula.co", path: path)
    body = +""
    Net::HTTP.start(url.host, 443, use_ssl: true, open_timeout: 1, read_timeout: 1, max_retries: 0) do |http|
      http.request(Net::HTTP::Get.new(url)) do |response|
        return body unless response.is_a?(Net::HTTPSuccess)

        response.read_body do |chunk|
          body << chunk.byteslice(0, MAX_PREVIEW_BYTES - body.bytesize)
          # Unwind the request so Net::HTTP closes the connection instead of rereading a partial body.
          return body if body.bytesize == MAX_PREVIEW_BYTES
        end
      end
    end
    body
  end
  private_class_method :cover_metadata
end
