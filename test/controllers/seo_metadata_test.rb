require "test_helper"

class SeoMetadataTest < ActionDispatch::IntegrationTest
  test "landing page renders descriptive title, meta description, Open Graph, Twitter Card and favicon" do
    get root_path

    assert_response :success
    expected_title = "Sabai — Short-Term Rental Cleaning & Turnover Management"
    expected_desc = "Sabai connects short-term rental hosts and local cleaners to schedule, " \
                    "track, and complete turnovers effortlessly."

    assert_select "title", text: expected_title
    assert_select "meta[name='description'][content=?]", expected_desc

    assert_select "meta[property='og:title'][content=?]", expected_title
    assert_select "meta[property='og:type'][content='website']"
    assert_select "meta[property='og:url'][content='http://www.example.com/']"
    assert_select "meta[property='og:description'][content=?]", expected_desc
    assert_select "meta[property='og:site_name'][content='Sabai']"
    assert_select "meta[property='og:image:width'][content='1200']"
    assert_select "meta[property='og:image:height'][content='630']"
    assert_select "meta[property='og:image:alt'][content='Sabai — Hosting turnover, simplified.']"

    og_image = css_select("meta[property='og:image']").first["content"]
    assert_match(%r{\Ahttps?://www\.example\.com/assets/og-image.*\.png\z}, og_image)

    assert_select "meta[name='twitter:card'][content='summary_large_image']"
    assert_select "meta[name='twitter:title'][content=?]", expected_title
    assert_select "meta[name='twitter:description'][content=?]", expected_desc
    assert_select "meta[name='twitter:image'][content=?]", og_image
    assert_select "meta[name='twitter:image:alt'][content='Sabai — Hosting turnover, simplified.']"

    assert_select "link[rel='icon'][href='/favicon.ico']"
    assert_select "link[rel='icon'][href='/icon-32.png']"
    assert_select "link[rel='icon'][href='/icon.svg']"
    assert_select "link[rel='apple-touch-icon'][href='/apple-touch-icon.png']"
  end

  test "public pages render distinct descriptive titles and meta descriptions" do
    pages = {
      visitor_chat_path => [
        "Ask Sabai — How Short-Term Rental Cleaning Works | Sabai",
        "Ask how Sabai connects short-term rental Hosts and Cleaners before creating an account."
      ],
      new_user_session_path => [
        "Log in to Sabai — Short-Term Rental Turnover Management",
        "Log in to your Sabai workspace to manage short-term rental cleanings, turnovers, and schedules."
      ],
      new_user_registration_path => [
        "Create a Sabai Account — Join as a Host or Cleaner",
        "Create your free Sabai account as a short-term rental host or local cleaner to simplify every turnover."
      ],
      new_user_password_path => [
        "Reset Your Password | Sabai",
        "Request password reset instructions for your Sabai account."
      ]
    }

    pages.each do |path, (title, description)|
      get path

      assert_response :success
      assert_select "title", text: title
      assert_select "meta[name='description'][content=?]", description
      assert_select "meta[property='og:title'][content=?]", title
      assert_select "meta[property='og:description'][content=?]", description
      assert_select "meta[property='og:url'][content=?]", "http://www.example.com#{path}"
      assert_select "meta[name='twitter:title'][content=?]", title
      assert_select "meta[name='twitter:description'][content=?]", description
    end
  end

  test "public assistant metadata follows Brazilian Portuguese" do
    get visitor_chat_path, headers: { "Accept-Language" => "pt-BR" }

    assert_response :success
    title = "Pergunte ao Sabai — Limpeza para aluguel por temporada | Sabai"
    description = "Saiba como o Sabai conecta Hosts de aluguel por temporada e Cleaners antes de criar uma conta."
    assert_select "title", text: title
    assert_select "meta[name='description'][content=?]", description
    assert_select "meta[property='og:description'][content=?]", description
    assert_select "meta[name='twitter:description'][content=?]", description
  end

  test "configured DOMAIN produces absolute canonical and social image URLs" do
    original = ENV.to_h.slice("DOMAIN", "APP_HOST")
    ENV.update("DOMAIN" => "https://sabai.example.test/", "APP_HOST" => nil)

    get root_path
    assert_response :success
    assert_select "meta[property='og:url'][content='https://sabai.example.test/']"

    og_image = css_select("meta[property='og:image']").first["content"]
    assert_match(%r{\Ahttps://sabai\.example\.test/assets/og-image.*\.png\z}, og_image)
    assert_select "meta[name='twitter:image'][content=?]", og_image
  ensure
    ENV.update("DOMAIN" => nil, "APP_HOST" => nil)
    ENV.update(original)
  end

  test "Open Graph image exists in app/assets/images as a 1200x630 PNG" do
    path = Rails.root.join("app/assets/images/og-image.png")
    assert_predicate path, :exist?, "Expected app/assets/images/og-image.png to exist"

    header = path.binread(24)
    assert_equal "\x89PNG\r\n\x1a\n".b, header[0, 8]
    width, height = header[16, 8].unpack("N2")
    assert_equal [1200, 630], [width, height]
  end

  test "custom 404 and 500 pages preserve noindex metadata" do
    %w[404.html 500.html].each do |filename|
      html = Rails.root.join("public", filename).read
      assert_includes html, '<meta name="robots" content="noindex, nofollow">'
    end
  end

  test "google search console verification tag appears only when configured" do
    previous = ENV.fetch("GOOGLE_SITE_VERIFICATION", nil)

    ENV.delete("GOOGLE_SITE_VERIFICATION")
    get root_path
    assert_select "meta[name='google-site-verification']", count: 0

    ENV["GOOGLE_SITE_VERIFICATION"] = "token-de-teste"
    get root_path
    assert_select "meta[name='google-site-verification'][content='token-de-teste']", count: 1
  ensure
    previous ? ENV["GOOGLE_SITE_VERIFICATION"] = previous : ENV.delete("GOOGLE_SITE_VERIFICATION")
  end
end
