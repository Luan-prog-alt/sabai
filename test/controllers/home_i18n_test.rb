require "test_helper"

class HomeI18nTest < ActionDispatch::IntegrationTest
  test "landing page renders English content by default" do
    get root_path

    assert_response :success
    assert_select "html[lang='en']", count: 1
    assert_select "title", text: "Sabai — Short-Term Rental Cleaning & Turnover Management"
    assert_select "header.sabai-home-nav nav[aria-label='Main navigation']" do
      assert_select "a", text: "How it works"
      assert_select "a", text: "For Hosts"
      assert_select "a", text: "For Cleaners"
    end
    assert_select ".sabai-home-actions a", text: "Log in"
    assert_select ".sabai-home-actions a", text: "Get started"
    assert_select ".sabai-home-intro-heading", text: "Find, plan and manage cleanings."
    assert_rotating_questions(I18n.t("home.hero.rotating_questions", locale: :en))
    assert_select "#hosts h3", text: "Keep your rentals ready."
    assert_select "#cleaners h3", text: "More opportunities, more independence."
    assert_select ".sabai-home-storytelling-stage" \
                  "[data-home-storytelling-schedule-count-template-value='{count} jobs']" \
                  "[data-home-storytelling-route-count-template-value='{count} / 3 jobs']", count: 1
    assert_select "#story-map-route-count", text: "0 / 3 jobs"
    assert_select "#story-brand-tagline text", text: "hosting turnover, simplified"
    assert_select "footer.sabai-home-footer nav", count: 0
    assert_select "footer.sabai-home-footer .sabai-home-footer-credits",
                  text: "Developed by Luis, Yasmim & Luan — Le Wagon, Batch #2395."
    assert_select "footer.sabai-home-footer small", text: /© \d{4} Sabai/
  end

  test "landing page translates content, SEO metadata, accessibility labels and animation into pt-BR" do
    patch locale_path, params: { locale: "pt-BR", return_to: root_path }
    follow_redirect!

    assert_response :success
    assert_select "html[lang='pt-BR']", count: 1
    assert_pt_seo_and_nav
    assert_pt_sections_and_footer
    assert_pt_storytelling_banner
  end

  test "switching back from pt-BR to en restores English landing page and keeps visitor chat functional" do
    patch locale_path, params: { locale: "pt-BR", return_to: root_path }
    patch locale_path, params: { locale: "en", return_to: root_path }
    follow_redirect!

    assert_response :success
    assert_select "html[lang='en']", count: 1
    assert_select ".sabai-home-intro-heading", text: "Find, plan and manage cleanings."
    assert_rotating_questions(I18n.t("home.hero.rotating_questions", locale: :en))
    assert_select "#hosts h3", text: "Keep your rentals ready."
    assert_select "#cleaners h3", text: "More opportunities, more independence."
    assert_select "#visitor_chat_form form[action='#{visitor_chat_path}']", count: 1
  end

  private

  def assert_pt_seo_and_nav
    pt_title = "Sabai — Limpeza e Preparo entre Estadias para Aluguel por Temporada"
    pt_desc = "O Sabai conecta Hosts de aluguel por temporada e Cleaners locais para agendar, " \
              "acompanhar e concluir o preparo entre estadias com simplicidade."

    assert_select "title", text: pt_title
    assert_select "meta[name='description'][content=?]", pt_desc
    assert_select "meta[property='og:title'][content=?]", pt_title
    assert_select "meta[property='og:description'][content=?]", pt_desc
    assert_select "meta[name='twitter:title'][content=?]", pt_title
    assert_select "meta[name='twitter:description'][content=?]", pt_desc

    assert_select "header.sabai-home-nav nav[aria-label='Navegação principal']" do
      assert_select "a", text: "Como funciona"
      assert_select "a", text: "Para Hosts"
      assert_select "a", text: "Para Cleaners"
      assert_select "a", text: "FAQ"
    end
    assert_select ".sabai-home-actions a", text: "Entrar"
    assert_select ".sabai-home-actions a", text: "Começar"
  end

  def assert_pt_sections_and_footer
    assert_select "section.sabai-home-hero[aria-label='Pergunte ao Sabai e veja como o Sabai conecta Hosts e Cleaners']"
    assert_rotating_questions(I18n.t("home.hero.rotating_questions", locale: :'pt-BR'))
    assert_select ".sabai-home-intro-heading", text: "Encontre, planeje e gerencie limpezas."
    assert_select ".sabai-home-about h2", text: "Gestão do preparo entre estadias para aluguel por temporada."
    assert_select "section.sabai-home-audiences[aria-label='Comece no Sabai']"
    assert_select "#hosts h3", text: "Mantenha seus imóveis sempre prontos."
    assert_select "#hosts img.sabai-home-image-host[src*='sabai-keys'][alt*='Sabai']", count: 1
    assert_select "#cleaners h3", text: "Mais oportunidades, mais autonomia."
    assert_select "#cleaners img.sabai-home-image-cleaner[src*='sabai-linens'][alt*='estadias']", count: 1
    assert_select "#how-it-works h2", text: "Como funciona"
    assert_select "#host-flow-title", text: "Para Hosts"
    assert_select "#cleaner-flow-title", text: "Para Cleaners"
    assert_select ".sabai-home-meaning h2", text: "Um pouco mais de Sabai."
    assert_select "#faq h2", text: "Perguntas frequentes"
    assert_select "#faq summary", text: "O que é o Sabai?"
    assert_select "footer.sabai-home-footer nav", count: 0
    assert_select "footer.sabai-home-footer .sabai-home-footer-credits",
                  text: "Desenvolvido por Luis, Yasmim e Luan — Le Wagon, turma #2395."
    assert_select "footer.sabai-home-footer p", text: "Gestão do preparo entre estadias para aluguel por temporada."
    assert_select "footer.sabai-home-footer small", text: /© \d{4} Sabai/
  end

  def assert_pt_storytelling_banner
    assert_select ".sabai-home-storytelling-stage" \
                  "[data-home-storytelling-schedule-count-template-value='{count} limpezas']" \
                  "[data-home-storytelling-route-count-template-value='{count} / 3 feitos']", count: 1
    assert_select "#story-banner-title", text: "Sabai — Preparo entre estadias, simplificado"
    assert_select "#story-map-route-badge text", text: "Dia da Cleaner"
    assert_select "#story-map-route-count", text: "0 / 3 feitos"
    assert_select "#story-phone-cta text", text: "Solicitar limpeza"
    assert_select "#story-cleaner-accept-btn text", text: "Aceitar"
    assert_select "#story-cleaner-accepted-badge text", text: "Aceito"
    assert_select "#story-cleaner-sched-count", text: "3 limpezas"
    assert_select "#story-outcomes-header text", text: "Host · 3 imóveis prontos"
    assert_select "#story-outcomes-header text", text: "Cleaner · 3 limpezas concluídas"
    assert_select "#story-status-card-1 text", text: "Limpeza concluída"
    assert_select "#story-puzzle-piece-left text", text: "Hosts"
    assert_select "#story-puzzle-piece-right text", text: "Cleaners"
    assert_select "#story-brand-tagline text", text: "preparo entre estadias, simplificado"
  end

  def assert_rotating_questions(expected)
    element = css_select(".sabai-home-ask[data-landing-chat-questions-value]").first
    assert element, "Expected .sabai-home-ask to carry rotating questions"
    assert_equal expected, JSON.parse(element["data-landing-chat-questions-value"])
  end
end
