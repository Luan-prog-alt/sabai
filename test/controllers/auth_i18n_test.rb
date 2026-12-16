require "test_helper"
require_relative "../support/booking_test_helpers"

class AuthI18nTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  test "authentication pages default to English with accessible password controls" do
    get new_user_session_path
    assert_response :success
    assert_select "html[lang='en']", count: 1
    assert_select "title", text: "Log in to Sabai — Short-Term Rental Turnover Management"
    assert_select "h1", text: "Welcome back"
    assert_brand_back_link(label: "Back to Sabai homepage")
    assert_select ".sabai-password-toggle .visually-hidden", text: "Show password"

    get new_user_registration_path
    assert_response :success
    assert_select "h1", text: "Create your account"
    assert_brand_back_link(label: "Back to Sabai homepage")
    assert_select ".sabai-role strong", text: "Host"
    assert_select ".sabai-role strong", text: "Cleaner"
    assert_select ".form-text", text: "6 characters minimum"
    assert_select ".sabai-password-toggle .visually-hidden", text: "Show password confirmation"

    get new_user_password_path
    assert_response :success
    assert_select "h2", text: "Forgot your password?"
    assert_select "input[type='submit'][value='Send me password reset instructions']"
  end

  test "sign in, sign up, forgot password and reset password render in pt-BR with SEO metadata" do
    switch_to_portuguese!
    assert_pt_sign_in_page
    assert_pt_sign_up_page
    assert_pt_password_pages
  end

  test "invalid login credentials render visible localized error inline without duplicates or account enumeration" do
    host = create_user(:host, "auth-i18n-invalid@example.test", password: "password123")
    turbo_headers = { "ACCEPT" => "text/vnd.turbo-stream.html, text/html, application/xhtml+xml" }

    [host.email, "nonexistent@example.test"].each do |email|
      post user_session_path, params: { user: { email: email, password: "wrong-password" } }, headers: turbo_headers
      assert_response :unprocessable_entity
      assert_select "html[lang='en']", count: 1
      assert_select "main.sabai-auth .sabai-auth-feedback--alert[role='alert']",
                    text: "Invalid email or password.", count: 1
      assert_select ".alert", count: 0
    end

    switch_to_portuguese!

    [host.email, "nonexistent@example.test"].each do |email|
      post user_session_path, params: { user: { email: email, password: "wrong-password" } }, headers: turbo_headers
      assert_response :unprocessable_entity
      assert_select "html[lang='pt-BR']", count: 1
      assert_select "main.sabai-auth .sabai-auth-feedback--alert[role='alert']",
                    text: "E-mail ou senha inválidos.", count: 1
      assert_select ".alert", count: 0
    end
  end

  test "sign in errors, sign in success and sign out render localized messages and preserve pt-BR" do
    host = create_user(:host, "auth-i18n-host@example.test", password: "password123")
    switch_to_portuguese!

    post user_session_path, params: { user: { email: host.email, password: "wrong-password" } }
    assert_response :unprocessable_entity
    assert_select "html[lang='pt-BR']", count: 1
    assert_select "main.sabai-auth .sabai-auth-feedback--alert[role='alert']",
                  text: "E-mail ou senha inválidos.", count: 1
    assert_select ".alert", count: 0

    post user_session_path, params: { user: { email: host.email, password: "password123" } }
    assert_redirected_to host_bookings_path
    follow_redirect!
    assert_response :success
    assert_select "html[lang='pt-BR']", count: 1
    assert_select ".alert", text: /Você entrou na sua conta\./

    delete destroy_user_session_path
    assert_redirected_to root_path
    follow_redirect!
    assert_response :success
    assert_select "html[lang='pt-BR']", count: 1
    assert_select ".alert", text: /Você saiu da sua conta\./
  end

  test "sign up validation errors render in pt-BR while preserving form values and selected role" do
    switch_to_portuguese!
    attributes = {
      name: "Carla Teste",
      email: "carla-pt@example.test",
      role: "cleaner",
      password: "123",
      password_confirmation: "mismatch"
    }

    assert_no_difference("User.count") { post user_registration_path, params: { user: attributes } }
    assert_response :unprocessable_entity
    assert_select "html[lang='pt-BR']", count: 1
    assert_select ".alert", text: /Revise os campos abaixo:/
    assert_select ".invalid-feedback", text: /mínimo de 6 caracteres/
    assert_select ".invalid-feedback", text: /não confere com Senha/
    assert_select "input[name='user[name]'][value='Carla Teste']"
    assert_select "input[name='user[email]'][value='carla-pt@example.test']"
    assert_select "input[type='radio'][name='user[role]'][value='cleaner'][checked]"

    attributes.merge!(password: "password123", password_confirmation: "password123")
    assert_difference("User.count") { post user_registration_path, params: { user: attributes } }
    assert_redirected_to cleaner_bookings_path
    follow_redirect!
    assert_response :success
    assert_select "html[lang='pt-BR']", count: 1
    assert_select ".alert", text: /Boas-vindas ao Sabai! Sua conta foi criada com sucesso\./
  end

  test "forgot password and password reset flows work in pt-BR with localized feedback" do
    user = create_user(:host, "auth-i18n-reset@example.test", password: "password123")
    switch_to_portuguese!

    post user_password_path, params: { user: { email: user.email } }
    assert_redirected_to new_user_session_path
    follow_redirect!
    assert_select "html[lang='pt-BR']", count: 1
    assert_select "main.sabai-auth .sabai-auth-feedback--notice[role='status']",
                  text: /instruções para redefinir sua senha/, count: 1
    assert_select ".alert", count: 0

    token = user.send(:set_reset_password_token)
    get edit_user_password_path(reset_password_token: token)
    assert_response :success
    assert_select "html[lang='pt-BR']", count: 1
    assert_select "h2", text: "Criar nova senha"

    put user_password_path,
        params: { user: { reset_password_token: token, password: "newpassword123",
                          password_confirmation: "newpassword123" } }
    assert_redirected_to host_bookings_path
    follow_redirect!
    assert_select "html[lang='pt-BR']", count: 1
    assert_select ".alert", text: /Sua senha foi alterada com sucesso\./
  end

  private

  def switch_to_portuguese!
    patch locale_path, params: { locale: "pt-BR", return_to: new_user_session_path }
    assert_response :see_other
  end

  def assert_brand_back_link(label:)
    assert_select ".sabai-auth-topbar a.sabai-brand.sabai-brand--back[href='#{root_path}'][aria-label=?]", label,
                  count: 1 do
      assert_select "i.fa-solid.fa-arrow-left.sabai-brand-back-icon[aria-hidden='true']", count: 1
      assert_select "span", text: "Sabai", count: 1
    end
  end

  def assert_pt_sign_in_page
    get new_user_session_path
    assert_response :success
    assert_select "html[lang='pt-BR']", count: 1
    assert_select "title", text: "Entrar no Sabai — Gestão do Preparo entre Estadias"
    assert_select "meta[name='description'][content=?]",
                  "Entre no seu painel do Sabai para gerenciar limpezas, preparos entre estadias e agendas."
    assert_select "h1", text: "Que bom ter você de volta"
    assert_brand_back_link(label: "Voltar para a página inicial do Sabai")
    assert_select "label[for='user_email']", text: /E-mail/
    assert_select "label[for='user_password']", text: /Senha/
    assert_select "label[for='user_remember_me']", text: /Lembrar de mim/
    assert_select "a", text: "Esqueceu sua senha?"
    assert_select "input[type='submit'][value='Entrar']"
    assert_select ".sabai-password-field[data-password-visibility-show-label-value='Mostrar senha']" \
                  "[data-password-visibility-hide-label-value='Ocultar senha']"
  end

  def assert_pt_sign_up_page
    get new_user_registration_path
    assert_response :success
    assert_select "title", text: "Criar conta no Sabai — Cadastre-se como Host ou Cleaner"
    assert_select "h1", text: "Crie sua conta"
    assert_brand_back_link(label: "Voltar para a página inicial do Sabai")
    assert_select "label[for='user_name']", text: /Nome completo/
    assert_select ".form-text", text: "Mínimo de 6 caracteres"
    assert_select ".sabai-role-picker legend", text: "Quero entrar como"
    assert_select ".sabai-role strong", text: "Host"
    assert_select ".sabai-role strong", text: "Cleaner"
    assert_select "input[type='submit'][value='Criar conta']"
    assert_select ".sabai-password-toggle .visually-hidden", text: "Mostrar confirmação de senha"
  end

  def assert_pt_password_pages
    get new_user_password_path
    assert_response :success
    assert_select "title", text: "Redefinir senha | Sabai"
    assert_select "h2", text: "Esqueceu sua senha?"
    assert_select "input[type='submit'][value='Enviar instruções de redefinição']"
    assert_select "a", text: "Entrar"
    assert_select "a", text: "Criar conta"

    user = create_user(:cleaner, "auth-i18n-edit-pw@example.test")
    token = user.send(:set_reset_password_token)
    get edit_user_password_path(reset_password_token: token)
    assert_response :success
    assert_select "title", text: "Escolher nova senha | Sabai"
    assert_select "h2", text: "Criar nova senha"
    assert_select "label[for='user_password']", text: /Nova senha/
    assert_select "label[for='user_password_confirmation']", text: /Confirmar nova senha/
    assert_select "input[type='submit'][value='Salvar nova senha']"
  end
end
