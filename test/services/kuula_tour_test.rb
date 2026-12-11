require "test_helper"
require "stringio"
require "zlib"

class KuulaTourTest < ActiveSupport::TestCase
  COVER_URL = "https://kuula.co/shareimg/example/cover.jpg"
  SHARE_URL = "https://kuula.co/share/abc12"

  test "a gzip response larger than the preview limit uses metadata within the limit" do
    html = %(<meta property="og:image" content="#{COVER_URL}">)
    html = html.ljust(KuulaTour::MAX_PREVIEW_BYTES + 64.kilobytes, " ")

    with_gzip_response(Zlib.gzip(html)) do
      assert_equal COVER_URL, KuulaTour.cover_url(KuulaTour.share_uri(SHARE_URL))
    end
  end

  test "a gzip response does not use metadata beyond the preview limit" do
    html = " " * KuulaTour::MAX_PREVIEW_BYTES + %(<meta property="og:image" content="#{COVER_URL}">)

    with_gzip_response(Zlib.gzip(html)) do
      assert_nil KuulaTour.cover_url(KuulaTour.share_uri(SHARE_URL))
    end
  end

  test "an unreadable gzip response leaves the cover unavailable" do
    with_gzip_response("invalid gzip") do
      assert_nil KuulaTour.cover_url(KuulaTour.share_uri(SHARE_URL))
    end
  end

  private

  def with_gzip_response(payload)
    original_start = Net::HTTP.method(:start)
    http = Object.new
    http.define_singleton_method(:request) do |request, &callback|
      raw_response = "HTTP/1.1 200 OK\r\nContent-Encoding: gzip\r\nContent-Length: #{payload.bytesize}\r\n\r\n".b
      socket = Net::BufferedIO.new(StringIO.new(raw_response + payload.b))
      response = Net::HTTPResponse.read_new(socket)
      response.decode_content = request.decode_content
      # Net::HTTP attempts to finish reading the body after the callback returns.
      response.reading_body(socket, request.response_body_permitted?) { callback.call(response) }
    end
    Net::HTTP.define_singleton_method(:start) { |*_, &callback| callback.call(http) }
    yield
  ensure
    Net::HTTP.define_singleton_method(:start, original_start)
  end
end
