require "test_helper"
require_relative "../support/booking_test_helpers"

class CleanerWorkspaceI18nTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "cleaner-i18n-host@example.test", name: "Ana Silva")
    @cleaner = create_user(:cleaner, "cleaner-i18n@example.test", name: "Carla Mendes",
                                                                  price_per_cleaning: 150,
                                                                  neighborhoods: "Ipanema",
                                                                  password: "password123")
    @property = create_property(@host, name: "Ipanema Sun Loft", neighborhood: "Ipanema",
                                       address: "Rua Visconde de Pirajá, 100")
    @starts_at = Time.zone.local(2026, 12, 16, 12, 0)
    @ends_at = @starts_at + 2.hours
    create_availability(@cleaner, @starts_at.wday)
  end

  test "cleaner overview, sidebar, and Brazilian Portuguese date formats work in en and pt-BR" do
    travel_to Time.zone.local(2026, 12, 15, 9, 0) do
      booking = request_booking(host: @host, cleaner: @cleaner, property: @property,
                                starts_at: @starts_at, ends_at: @ends_at)
      booking.accept!
      sign_in @cleaner

      get cleaner_bookings_path
      assert_response :success
      assert_select "html[lang='en']"
      assert_select "title", text: "Cleaner overview | Sabai"
      assert_select ".sabai-sidebar a[href=?]", cleaner_schedule_path, text: "My Schedule"
      assert_select ".sabai-overview-heading p", text: "Tuesday, December 15"
      assert_select "#calendar-heading", text: "December 2026"

      switch_to_portuguese(return_to: cleaner_bookings_path)
      follow_redirect!
      assert_response :success
      assert_select "html[lang='pt-BR']"
      assert_select "title", text: "Visão geral do Cleaner | Sabai"
      assert_select "h1", text: "Olá, Carla!"
      assert_select ".sabai-role-badge", text: "Cleaner"
      assert_select ".sabai-overview-heading p", text: "terça-feira, 15 de dezembro"
      assert_select "#calendar-heading", text: "dezembro de 2026"
      assert_select ".sabai-sidebar a[href=?]", cleaner_bookings_path, text: "Visão geral"
      assert_select ".sabai-sidebar a[href=?]", cleaner_requests_path, text: "Solicitações"
      assert_select ".sabai-sidebar a[href=?]", cleaner_schedule_path, text: "Minha agenda"
      assert_select ".sabai-sidebar a[href=?]", cleaner_jobs_path, text: "Buscar vagas"
      assert_select ".sabai-sidebar a[href=?]", cleaner_job_history_path, text: "Histórico"
      assert_select ".sabai-sidebar a[href=?]", edit_cleaner_plan_path, text: "Plano de repasse"
      assert_select ".sabai-metrics a[href=?]", cleaner_requests_path, text: "Solicitações pendentes"
      assert_select "#availability-heading", text: "Disponibilidade semanal"
    end
  end

  test "cleaner schedule, confirmation, requests, and booking details translate to pt-BR" do
    travel_to Time.zone.local(2026, 12, 15, 9, 0) do
      accepted = request_booking(host: @host, cleaner: @cleaner, property: @property,
                                 starts_at: @starts_at, ends_at: @ends_at)
      accepted.accept!
      pending_booking = request_booking(host: @host, cleaner: @cleaner, property: @property,
                                        starts_at: @starts_at + 3.hours, ends_at: @starts_at + 4.hours)
      sign_in @cleaner
      switch_to_portuguese(return_to: cleaner_schedule_path)

      get cleaner_schedule_path(date: "2026-12-16")
      assert_response :success
      assert_select "title", text: "Minha agenda | Sabai"
      assert_select "h1", text: "Minha agenda"
      assert_select "#heading-2026-12-16", text: "quarta-feira, 16 de dezembro"
      assert_select ".cleaner-confirmation-link", text: "Ver confirmação"

      get cleaner_schedule_path(date: "2026-12-16", view: "month")
      assert_response :success
      assert_select "#schedule-period-heading", text: "dezembro de 2026"

      get confirmation_cleaner_booking_path(accepted)
      assert_response :success
      assert_select "title", text: "Confirmação da limpeza | Sabai"
      assert_select "h1", text: "Limpeza confirmada, Carla!"
      assert_select "#property-access-heading", text: "Acesso ao imóvel"

      get cleaner_requests_path
      assert_response :success
      assert_select "title", text: "Solicitações de limpeza | Sabai"
      assert_select "h1", text: "Solicitações de limpeza"
      assert_select "button", text: "Aceitar"
      assert_select "button", text: "Recusar"

      get cleaner_booking_path(pending_booking)
      assert_response :success
      assert_select "#booking-information", text: "Detalhes da limpeza"
      assert_select ".sabai-booking-status", text: "Pendente"
      assert_select "a[href=?]", cleaner_requests_path, text: "Voltar para solicitações"
    end
  end

  test "cleaner jobs, history, payout plan, profile, and onboarding translate to pt-BR" do
    travel_to Time.zone.local(2026, 12, 15, 9, 0) do
      job = JobPost.create!(property: @property, starts_at: @starts_at, ends_at: @ends_at,
                            suggested_price: 160, status: :open)
      sign_in @cleaner
      switch_to_portuguese(return_to: cleaner_jobs_path)

      get cleaner_jobs_path
      assert_response :success
      assert_select "title", text: "Buscar vagas | Sabai"
      assert_select "h1", text: "Buscar vagas"
      assert_select "#job-result-count", text: "1 vaga encontrada"

      get cleaner_job_path(job)
      assert_response :success
      assert_select "title", text: "Detalhes da vaga | Sabai"
      assert_select "#job-heading", text: "Detalhes da vaga"
      assert_select "#payout-heading", text: "Quanto você receberia"
      assert_select "input[type='submit'][value='Candidatar-se à vaga']"

      get cleaner_job_history_path(from: "2026-12-20", to: "2026-12-10")
      assert_response :success
      assert_select "title", text: "Histórico | Sabai"
      assert_select "h1", text: "Histórico"
      assert_select ".cleaner-history-error", text: "A data inicial deve ser anterior ou igual à data final."

      get edit_cleaner_plan_path
      assert_response :success
      assert_select "title", text: "Plano de repasse | Sabai"
      assert_select "h1", text: "Plano de repasse"
      assert_select "input[type='submit'][value='Salvar plano']"

      get cleaner_profile_path
      assert_response :success
      assert_select "main header a[href=?]", edit_cleaner_profile_path, text: "Editar perfil"
      assert_select "#cleaner-availability-heading", text: "Disponibilidade semanal"
      assert_select "#availability dt", text: /-feira|Sábado|Domingo/

      get edit_cleaner_profile_path
      assert_response :success
      assert_select "h1", text: "Editar perfil"
      assert_select "#cleaner-availability-heading", text: "Disponibilidade semanal"
      assert_includes response.body, "Segunda-feira"
      assert_select "input[type='submit'][value='Salvar disponibilidade']"

      incomplete = create_user(:cleaner, "cleaner-onboarding@example.test",
                               price_per_cleaning: 0, neighborhoods: "")
      sign_in incomplete
      get cleaner_bookings_path
      assert_response :success
      assert_includes response.body, "Para receber novas solicitações de limpeza e se candidatar a vagas"
    end
  end

  test "refined flash toasts render Sabai green success, persistent alerts, and preserve inline auth errors" do
    post user_session_path, params: { user: { email: @cleaner.email, password: "password123" } }
    follow_redirect!
    assert_response :success
    assert_select ".sabai-flash-stack[data-turbo-temporary][aria-label='Notifications']", count: 1 do
      assert_select ".sabai-flash.sabai-flash--success[role='status'][aria-live='polite']" \
                    "[data-controller='flash'][data-flash-timeout-value='3000']", count: 1
      assert_select ".sabai-flash__message", text: "Signed in successfully."
      assert_select "button.sabai-flash__close[aria-label='Dismiss notification']", count: 1
    end

    switch_to_portuguese(return_to: cleaner_bookings_path)
    delete destroy_user_session_path
    follow_redirect!
    assert_response :success
    assert_select ".sabai-flash-stack[data-turbo-temporary][aria-label='Avisos']", count: 1 do
      assert_select ".sabai-flash.sabai-flash--success[data-flash-timeout-value='3000']", count: 1
      assert_select ".sabai-flash__message", text: "Você saiu da sua conta."
      assert_select "button.sabai-flash__close[aria-label='Fechar aviso']", count: 1
    end

    post user_session_path, params: { user: { email: @cleaner.email, password: "wrong-password" } }
    assert_response :unprocessable_entity
    assert_select ".sabai-auth-feedback--alert", text: "E-mail ou senha inválidos."
    assert_select ".sabai-flash-stack", count: 0

    sign_in @cleaner
    get host_bookings_path
    assert_redirected_to root_path
    follow_redirect!
    assert_redirected_to cleaner_bookings_path
    follow_redirect!
    assert_response :success
    assert_select ".sabai-flash.sabai-flash--error[role='alert'][aria-live='assertive']" \
                  "[data-flash-timeout-value='0']", count: 1
  end

  private

  def switch_to_portuguese(return_to:)
    patch locale_path, params: { locale: "pt-BR", return_to: return_to }
    assert_response :see_other
  end
end
