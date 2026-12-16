require "test_helper"
require_relative "../support/booking_test_helpers"

class HostWorkspaceI18nTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "i18n-host@example.test", name: "Ana Silva")
    @cleaner = create_user(:cleaner, "i18n-cleaner@example.test", name: "Carla Mendes", price_per_cleaning: 150)
    @property = create_property(@host, name: "Ipanema Sun Loft", neighborhood: "Ipanema")
    @starts_at = 2.days.from_now.change(hour: 12, min: 0, sec: 0)
    @ends_at = @starts_at + 2.hours
    create_availability(@cleaner, @starts_at.wday)
    @booking = request_booking(host: @host, cleaner: @cleaner, property: @property,
                               starts_at: @starts_at, ends_at: @ends_at)
  end

  test "host overview, shared chrome, and status filters render in English by default and translate to pt-BR" do
    sign_in @host

    get host_bookings_path
    assert_response :success
    assert_select "html[lang='en']"
    assert_select "title", text: "Host overview | Sabai"
    assert_select ".sabai-sidebar a[href=?]", host_properties_path, text: "Properties"
    assert_select ".sabai-metrics a[href=?]", host_bookings_path(filter: "pending", anchor: "cleanings"),
                  text: "Pending requests"
    assert_select ".sabai-role-badge", text: "Host"
    assert_select ".sabai-profile .sabai-locale-switcher"
    assert_select "#workspace-navigation .sabai-sidebar-locale .sabai-locale-switcher--inverse"

    switch_to_portuguese(return_to: host_bookings_path)
    follow_redirect!
    assert_response :success
    assert_select "html[lang='pt-BR']"
    assert_select "title", text: "Visão geral do Host | Sabai"
    assert_select "h1", text: "Olá, Ana!"
    assert_select ".sabai-role-badge", text: "Host"
    assert_select ".sabai-sidebar a[href=?]", host_bookings_path, text: "Visão geral"
    assert_select ".sabai-sidebar a[href=?]", host_properties_path, text: "Imóveis"
    assert_select ".sabai-sidebar a[href=?]", host_find_cleaners_path, text: "Encontrar Cleaners"
    assert_select ".sabai-sidebar a[href=?]", host_calendar_path, text: "Calendário"
    assert_select ".sabai-sidebar a[href=?]", host_job_posts_path, text: "Mural de vagas"
    assert_select ".sabai-sidebar a[href=?]", support_tickets_path, text: "Ajuda e Suporte"
    assert_select ".sabai-profile a[href=?]", edit_host_profile_path, text: "Meu perfil"
    assert_select ".sabai-metrics a[href=?]", host_bookings_path(filter: "today", anchor: "cleanings"),
                  text: "Limpezas de hoje"
    assert_select ".sabai-metrics a[href=?]", host_bookings_path(filter: "upcoming", anchor: "cleanings"),
                  text: "Próximas limpezas"
    assert_select ".sabai-metrics a[href=?]", host_bookings_path(filter: "pending", anchor: "cleanings"),
                  text: "Solicitações pendentes"
    assert_select ".sabai-metrics a[href=?]", host_bookings_path(filter: "attention", anchor: "cleanings"),
                  text: "Precisa de atenção"
    assert_includes response.body, "Ipanema Sun Loft"

    get host_bookings_path(filter: "pending")
    assert_response :success
    assert_select "#cleanings h1", text: "Solicitações pendentes"
    assert_select "#cleanings .sabai-booking-status", text: "Pendente"
    assert_select ".sabai-overview-back", text: "Voltar para a visão geral"
  end

  test "host calendar, properties, find cleaners, and cleaning details translate to pt-BR" do
    sign_in @host
    switch_to_portuguese(return_to: host_calendar_path)

    get host_calendar_path
    assert_response :success
    assert_select "title", text: "Calendário do Host | Sabai"
    assert_select "h1", text: "Calendário"
    assert_select ".host-calendar-nav a", text: "Hoje"
    assert_includes response.body, "Ipanema Sun Loft"

    get host_properties_path
    assert_response :success
    assert_select "title", text: "Meus imóveis | Sabai"
    assert_select "h1", text: "Meus imóveis"
    assert_select "a[href=?]", new_host_property_path, text: "Adicionar imóvel"
    assert_select "a[href=?]", new_host_property_booking_path(@property), text: "Solicitar limpeza"

    get new_host_property_path
    assert_response :success
    assert_select "h1", text: "Adicionar imóvel"
    assert_select "#property-details-heading", text: "Detalhes do imóvel"
    assert_select "#property-operational-heading", text: "Configurações de limpeza e reservas"

    post host_properties_path, params: { property: { name: "", bedrooms: 1, bathrooms: 1 } }
    assert_response :unprocessable_entity
    assert_includes response.body, "Nome do imóvel não pode ficar em branco"

    get new_host_property_booking_path(@property,
                                       cleaning_date: @starts_at.to_date.iso8601,
                                       start_time: "14:00", end_time: "16:00")
    assert_response :success
    assert_select "title", text: "Encontrar Cleaners | Sabai"
    assert_select "h1", text: "Encontrar Cleaners"
    assert_select "#booking-summary-title", text: "Resumo da solicitação"
    assert_select "legend", text: "1 Cleaner disponível"
    assert_includes response.body, "Selecionar Cleaner"

    get host_booking_path(@booking)
    assert_response :success
    assert_select "h1", text: "Ipanema Sun Loft"
    assert_select "#booking-timeline", text: "Linha do tempo"
    assert_select "#booking-information", text: "Detalhes da limpeza"
    assert_select "#messages-heading", text: "Mensagens"
    assert_select ".sabai-booking-status", text: "Pendente"
    assert_select "button", text: "Cancelar limpeza"
    assert_select "a[href=?]", host_bookings_path(anchor: "cleanings"), text: "Voltar para minhas limpezas"
  end

  test "host job board and profile translate to pt-BR" do
    job_post = JobPost.create!(property: @property, starts_at: @starts_at + 1.day,
                               ends_at: @starts_at + 1.day + 2.hours, suggested_price: 160,
                               status: :awaiting_payment)

    sign_in @host
    switch_to_portuguese(return_to: host_job_posts_path)

    get host_job_posts_path
    assert_response :success
    assert_select "title", text: "Mural de vagas | Sabai"
    assert_select "h1", text: "Mural de vagas"
    assert_select "a[href=?]", new_host_job_post_path, text: "Publicar vaga"
    assert_select ".sabai-booking-status", text: "Aguardando pagamento"

    get new_host_job_post_path
    assert_response :success
    assert_select "h1", text: "Publicar vaga"
    assert_select "input[type='submit'][value='Continuar para o pagamento']"

    get host_job_post_path(job_post)
    assert_response :success
    assert_select "h1", text: "Ipanema Sun Loft"
    assert_select "a[href=?]", checkout_host_job_post_path(job_post), text: "Ir para o pagamento"

    get checkout_host_job_post_path(job_post)
    assert_response :success
    assert_select "h1", text: "Confirmar e publicar"
    assert_select "button", text: "Confirmar pagamento e publicar"

    get edit_user_registration_path
    assert_redirected_to edit_host_profile_path(anchor: "account")
    follow_redirect!
    assert_select "h1", text: "Meu perfil"
    assert_select "h2", text: "Acesso à conta"
    assert_select "h2", text: "Excluir minha conta"
  end

  test "notifications, search, and help and support translate to pt-BR for host" do
    Notification.notify!(recipient: @host, actor: @cleaner, notifiable: @booking,
                         event_key: "booking_accepted", dedup_key: "i18n-test:#{@booking.id}")

    sign_in @host
    switch_to_portuguese(return_to: notifications_path)

    get notifications_path
    assert_response :success
    assert_select "title", text: "Notificações | Sabai"
    assert_select "h1", text: "Notificações"
    assert_select ".sabai-notification-title", text: "Limpeza aceita"
    assert_select "button", text: "Marcar todas como lidas"

    get search_path(q: "Ipanema")
    assert_response :success
    assert_select "title", text: "Busca | Sabai"
    assert_select "h1", text: "Busca"
    assert_select "#search-properties", text: "Imóveis"

    get support_tickets_path
    assert_response :success
    assert_select "title", text: "Ajuda e Suporte | Sabai"
    assert_select "h1", text: "Ajuda e Suporte"
    assert_select "#faq-heading", text: "Perguntas frequentes"
    assert_select "#support-history-heading", text: "Seus tickets de suporte"
    assert_includes response.body, Faq.for(:host).first.question_for(:'pt-BR')

    get new_support_ticket_path
    assert_response :success
    assert_select "h1", text: "Novo ticket"
    assert_select "input[type='submit'][value='Abrir ticket']"
  end

  test "shared navigation remains functional for cleaner and admin in pt-BR" do
    admin = create_user(:admin, "i18n-admin@example.test", name: "Admin User")

    sign_in @cleaner
    switch_to_portuguese(return_to: cleaner_bookings_path)
    get cleaner_bookings_path
    assert_response :success
    assert_select "html[lang='pt-BR']"
    assert_select "aside#workspace-sidebar-cleaner-#{@cleaner.id}[data-turbo-permanent]"
    assert_select ".sabai-sidebar a[href=?]", cleaner_requests_path
    assert_select ".sabai-sidebar a[href=?]", support_tickets_path, text: "Ajuda e Suporte"
    assert_select ".sabai-profile a[href=?]", edit_cleaner_profile_path, text: "Meu perfil"

    sign_in admin
    get admin_root_path
    assert_response :success
    assert_select ".sabai-sidebar a[href=?]", admin_bookings_path
  end

  private

  def switch_to_portuguese(return_to:)
    patch locale_path, params: { locale: "pt-BR", return_to: return_to }
    assert_response :see_other
  end
end
