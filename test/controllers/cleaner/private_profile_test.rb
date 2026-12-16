require "test_helper"
require_relative "../../support/booking_test_helpers"

class CleanerPrivateProfileTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @cleaner = create_user(:cleaner, "private-cleaner@example.test")
  end

  test "the cleaner edits optional private fields alongside their professional profile" do
    sign_in @cleaner
    patch locale_path, params: { locale: "pt-BR", return_to: edit_cleaner_profile_path }
    get edit_cleaner_profile_path

    assert_select "form[action=?] fieldset", cleaner_profile_path do
      assert_select "legend", text: "Informações privadas"
      %w[address postal_code rg_number cpf_number passport_number].each do |field|
        assert_select "input[name='user[#{field}]']:not([required])"
      end
      User::HOST_DOCUMENTS.each do |document|
        assert_select "input[type=file][name='user[#{document}]'][accept='application/pdf,image/jpeg,image/png']"
      end
    end

    patch cleaner_profile_path, params: { user: {
      address: "Rua Teste Particular, 25", postal_code: "01001-000", rg_number: "12.345.678-9",
      cpf_number: "123.456.789-00", passport_number: "XP123456", rg_document: png_upload
    } }

    assert_redirected_to edit_cleaner_profile_path
    @cleaner.reload
    assert_equal "Rua Teste Particular, 25", @cleaner.address
    assert_equal "01001-000", @cleaner.postal_code
    assert_equal "Downtown", @cleaner.neighborhoods
    assert_predicate @cleaner, :cleaner_profile_complete?
    assert @cleaner.rg_document.attached?
    %i[rg_number cpf_number passport_number].each do |number|
      assert @cleaner.public_send(number).present?
      assert_not_includes @cleaner.ciphertext_for(number), @cleaner.public_send(number)
    end

    follow_redirect!
    assert_select "input[name='user[address]'][value='Rua Teste Particular, 25']"
    assert_select "main a[href*='/rails/active_storage/']", count: 0

    get cleaner_profile_path
    assert_response :success
    assert_select "main fieldset, main form", count: 0
    [@cleaner.address, @cleaner.postal_code, @cleaner.rg_number, @cleaner.cpf_number, @cleaner.passport_number,
     @cleaner.rg_document.filename.to_s].each do |private_value|
      assert_not_includes response.body, private_value
    end
  end

  test "rejected document replacements keep the saved file and report the validation error" do
    sign_in @cleaner
    patch cleaner_profile_path, params: { user: { rg_document: png_upload } }
    original = @cleaner.reload.rg_document.blob

    disguised = Rack::Test::UploadedFile.new(StringIO.new("Not an image"), "image/png", original_filename: "fake.png")
    patch cleaner_profile_path, params: { user: { rg_document: disguised } }

    assert_response :unprocessable_entity
    assert_select "[role=alert] li", text: /must be a PDF, JPEG or PNG/
    assert_equal original.id, @cleaner.reload.rg_document.blob.id
    assert_select "#cleaner-profile-rg_document-hint", text: /private-rg\.png/
  end

  test "private writes require the cleaner role and cannot target another account or reference its blob" do
    other = create_user(
      :cleaner, "other-private-cleaner@example.test", address: "Other private address", rg_document: png_upload
    )

    patch cleaner_profile_path, params: { user: { address: "Unauthorized" } }
    assert_redirected_to new_user_session_path

    sign_in create_user(:host, "private-profile-host@example.test")
    get edit_cleaner_profile_path
    assert_redirected_to root_path
    patch cleaner_profile_path, params: { user: { address: "Wrong role", id: @cleaner.id } }
    assert_redirected_to root_path

    sign_in @cleaner
    patch cleaner_profile_path, params: { user: {
      id: other.id, address: "My private address", rg_document: other.rg_document.blob.signed_id
    } }

    assert_redirected_to edit_cleaner_profile_path
    assert_equal "My private address", @cleaner.reload.address
    assert_not @cleaner.rg_document.attached?
    assert_equal "Other private address", other.reload.address
  end

  test "admin test sessions can edit professional fields without reading or writing private fields" do
    @cleaner.update!(address: "Private residence", rg_number: "12.345.678-9")
    sign_in create_user(:admin, "private-profile-admin@example.test")
    post admin_impersonation_path, params: { impersonation: { email: @cleaner.email } }
    assert_redirected_to cleaner_bookings_path

    get edit_cleaner_profile_path
    assert_response :success
    assert_select "input[name='user[address]'], input[name='user[rg_document]']", count: 0
    assert_select "main form[action=?]", user_registration_path, count: 0
    assert_not_includes response.body, "Private residence"
    assert_not_includes response.body, "12.345.678-9"

    patch cleaner_profile_path, params: { user: {
      bio: "Tested bio", address: "Attempted change", rg_document: png_upload
    } }
    assert_redirected_to edit_cleaner_profile_path
    assert_equal "Tested bio", @cleaner.reload.bio
    assert_equal "Private residence", @cleaner.address
    assert_not @cleaner.rg_document.attached?
  end

  test "the cleaner account cards follow availability and stay off the read-only profile" do
    get edit_user_registration_path
    assert_redirected_to new_user_session_path

    sign_in @cleaner
    get edit_user_registration_path
    assert_redirected_to edit_cleaner_profile_path(anchor: "account")
    follow_redirect!

    assert_select "main > section#availability + section#account form[action=?]", user_registration_path do
      assert_select "input[name=_method][value=put]"
      %w[email password password_confirmation current_password].each do |field|
        assert_select "input[name='user[#{field}]']"
      end
      assert_select "input[name='user[address]']", count: 0
    end
    assert_select "section#account + section form[action=?]", user_registration_path do
      assert_select "input[name=_method][value=delete]"
      assert_select "button[data-turbo-confirm]"
    end

    get cleaner_profile_path
    assert_select "main #account, main form", count: 0
  end

  test "the cleaner account form validates credentials and returns to the same profile" do
    create_availability(@cleaner, 1)
    sign_in @cleaner
    original_email = @cleaner.email
    credentials = {
      email: "updated-cleaner@example.test", password: "new-password", password_confirmation: "new-password"
    }

    put user_registration_path, params: { user: credentials.merge(current_password: "wrong") }

    assert_response :unprocessable_entity
    assert_select "main h1", text: "Edit profile"
    assert_select "#account .invalid-feedback, #account .alert", minimum: 1
    assert_select "#availability input[name='availabilities[1][starts_at]'][value='08:00']"
    assert_select "form[action=?] [role=alert]", cleaner_profile_path, count: 0
    assert_equal original_email, @cleaner.reload.email
    assert @cleaner.valid_password?("password")

    put user_registration_path, params: { user: credentials.merge(current_password: "password") }

    assert_redirected_to edit_cleaner_profile_path(anchor: "account")
    assert_equal credentials[:email], @cleaner.reload.email
    assert @cleaner.valid_password?("new-password")
  end

  test "document upload filenames are redacted in request log parameters" do
    sign_in @cleaner
    documents = User::HOST_DOCUMENTS.index_with { |name| png_upload(filename: "profile-filter-synthetic-#{name}.png") }
    parameters = []
    record_parameters = ->(event) { parameters << event.payload[:params] }

    ActiveSupport::Notifications.subscribed(record_parameters, "start_processing.action_controller") do
      patch cleaner_profile_path, params: { user: documents }
    end

    assert_redirected_to edit_cleaner_profile_path
    User::HOST_DOCUMENTS.each do |name|
      assert_equal "[FILTERED]", parameters.sole.fetch("user").fetch(name.to_s)
    end
    assert_not_includes parameters.inspect, "profile-filter-synthetic-"
  end

  private

  def png_upload(filename: "private-rg.png")
    path = Rails.root.join("public/icon-32.png")
    Rack::Test::UploadedFile.new(path, "image/png", original_filename: filename)
  end
end
