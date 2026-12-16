require "test_helper"
require_relative "../../support/booking_test_helpers"

class HostProfilesTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "profile-host@example.test", name: "Ana Host")
  end

  test "the profile menu of a host opens the host profile" do
    sign_in @host

    get host_properties_path

    assert_select ".sabai-profile-menu a[href=?]", edit_host_profile_path
  end

  test "one page holds the profile form, the properties links and the account access" do
    sign_in @host

    get edit_host_profile_path

    assert_response :success
    assert_select "a[href=?]", host_properties_path
    assert_select "form[action=?]", host_profile_path do
      %w[name phone address postal_code rg_number cpf_number passport_number].each do |field|
        assert_select "input[name='user[#{field}]']", count: 1
      end
      %w[rg_document cpf_document passport_document].each do |document|
        assert_select "input[type=file][name='user[#{document}]'][accept='application/pdf,image/jpeg,image/png']"
      end
      assert_select "input[name='user[email]']", count: 0
    end
    assert_select "section#account form[action=?]", user_registration_path do
      assert_select "input[name=_method][value=put]"
      assert_select "input[name='user[email]'][value=?]", @host.email
      assert_select "input[name='user[current_password]']"
    end
    assert_select "form[action=?] input[name=_method][value=delete]", user_registration_path
  end

  test "the Devise account page sends a host to the profile page" do
    sign_in @host

    get edit_user_registration_path

    assert_redirected_to edit_host_profile_path(anchor: "account")
  end

  test "changing the email from the profile page needs the current password and returns to the profile" do
    sign_in @host

    put user_registration_path, params: { user: { email: "ana.nova@example.test", current_password: "wrong" } }

    assert_response :unprocessable_entity
    assert_select "h1", text: "My profile"
    assert_select "section#account .invalid-feedback, section#account .alert", minimum: 1
    assert_equal "profile-host@example.test", @host.reload.email

    put user_registration_path, params: { user: { email: "ana.nova@example.test", current_password: "password" } }

    assert_redirected_to edit_host_profile_path(anchor: "account")
    assert_equal "ana.nova@example.test", @host.reload.email
  end

  test "during an admin test session the account access stays hidden" do
    sign_in create_user(:admin, "profile-admin@example.test")
    post admin_impersonation_path, params: { impersonation: { email: @host.email } }

    get edit_host_profile_path

    assert_response :success
    assert_select "section#account form", count: 0
    assert_select "form[action=?] input[name=_method][value=delete]", user_registration_path, count: 0
    assert_select "section#account", text: /stay with the owner/
  end

  test "saves contact details, encrypted document numbers and a PDF copy" do
    sign_in @host

    patch host_profile_path, params: { user: {
      name: "Ana Souza", phone: "+55 11 99999-0000", address: "Rua das Flores, 10", postal_code: "01001-000",
      cpf_number: "123.456.789-00", cpf_document: pdf_upload, email: "hijack@example.test"
    } }

    assert_redirected_to edit_host_profile_path
    @host.reload
    assert_equal "Ana Souza", @host.name
    assert_equal "01001-000", @host.postal_code
    assert_equal "123.456.789-00", @host.cpf_number
    assert_not_includes @host.ciphertext_for(:cpf_number), "123.456.789-00"
    assert @host.cpf_document.attached?
    assert_equal "profile-host@example.test", @host.email, "email changes stay on the Devise account page"
  end

  test "accepts a PNG copy" do
    sign_in @host

    patch host_profile_path, params: { user: { rg_document: png_upload } }

    assert_redirected_to edit_host_profile_path
    assert @host.reload.rg_document.attached?
  end

  test "rejects a file whose content is not a PDF, JPEG or PNG, even with an allowed extension" do
    sign_in @host

    patch host_profile_path, params: { user: { passport_document: fake_png_upload } }

    assert_response :unprocessable_entity
    assert_select ".sabai-verified-badge", count: 0
    assert_not @host.reload.passport_document.attached?
  end

  test "rejects a document larger than 5 MB" do
    sign_in @host
    big = Tempfile.new(%w[big .pdf]).tap do |file|
      file.binmode
      file.write("%PDF-1.4\n#{'0' * (User::DOCUMENT_MAX_SIZE + 1)}")
      file.rewind
    end

    patch host_profile_path, params: { user: { cpf_document: Rack::Test::UploadedFile.new(big.path, "application/pdf") } }

    assert_response :unprocessable_entity
    assert_not @host.reload.cpf_document.attached?
  end

  test "an incomplete profile shows no verified badge on the profile or the properties" do
    create_property(@host)
    @host.update!(phone: "+55 11 99999-0000")
    sign_in @host

    get edit_host_profile_path

    assert_select ".sabai-verified-badge", count: 0

    get host_properties_path

    assert_select ".sabai-verified-badge", count: 0
  end

  test "a complete profile verifies the host and badges every property" do
    create_property(@host)
    @host.update!(phone: "+55 11 99999-0000", address: "Rua das Flores, 10", postal_code: "01001-000",
                  rg_number: "12.345.678-9", cpf_number: "123.456.789-00", passport_number: "FX123456",
                  rg_document: png_upload, cpf_document: pdf_upload, passport_document: png_upload)
    sign_in @host

    assert @host.verified_host?

    get edit_host_profile_path

    assert_select ".sabai-overview-header .sabai-verified-badge", text: /Verified profile/

    get host_properties_path

    assert_select ".sabai-host-property-card .sabai-verified-badge", count: 1
  end

  test "cleaners and visitors cannot open the host profile" do
    sign_in create_user(:cleaner, "profile-cleaner@example.test")

    get edit_host_profile_path

    assert_redirected_to root_path

    sign_out :user
    get edit_host_profile_path

    assert_redirected_to new_user_session_path
  end

  test "adds replaces and explicitly removes a profile photo without changing host documents" do
    @host.update!(rg_document: png_upload)
    document_id = @host.rg_document.blob.id
    sign_in @host

    get edit_host_profile_path
    assert_select "form[action=?][enctype='multipart/form-data']", host_profile_path do
      assert_select "input[type=file][name='user[profile_photo_upload]'][accept='image/jpeg,image/png,image/webp']"
    end

    patch host_profile_path, params: { user: { profile_photo_upload: png_upload } }
    assert_redirected_to edit_host_profile_path
    original_id = @host.reload.profile_photo.blob.id

    patch host_profile_path, params: { user: { name: "Ana Souza", remove_profile_photo: "0" } }
    assert_redirected_to edit_host_profile_path
    assert_equal original_id, @host.reload.profile_photo.blob.id

    replacement_path = Rails.root.join("app/assets/images/sabai-keys.webp")
    replacement = Rack::Test::UploadedFile.new(replacement_path, "text/plain")
    patch host_profile_path, params: { user: { profile_photo_upload: replacement } }
    assert_redirected_to edit_host_profile_path
    refute_equal original_id, @host.reload.profile_photo.blob.id
    assert_equal "image/webp", @host.profile_photo.blob.content_type
    assert_equal File.binread(replacement_path), @host.profile_photo.download
    assert_equal 1, ActiveStorage::Attachment.where(record: @host, name: "profile_photo").count
    follow_redirect!
    assert_select ".sabai-profile-toggle img[src^='/rails/active_storage/']"
    assert_select "input[type=checkbox][name='user[remove_profile_photo]']"

    patch host_profile_path, params: { user: { remove_profile_photo: "1" } }
    assert_redirected_to edit_host_profile_path
    assert_not @host.reload.profile_photo.attached?
    assert_equal document_id, @host.rg_document.blob.id
    follow_redirect!
    assert_select ".sabai-profile-toggle span", text: "AS"
  end

  test "rejects disguised content instead of replacing the existing profile photo" do
    sign_in @host
    patch host_profile_path, params: { user: { profile_photo_upload: png_upload } }
    original_id = @host.reload.profile_photo.blob.id

    patch host_profile_path, params: { user: { profile_photo_upload: fake_png_upload, remove_profile_photo: "1" } }

    assert_response :unprocessable_entity
    assert_select "[role=alert] li", text: "Profile photo must be a JPEG, PNG or WebP image"
    assert_select ".sabai-profile-toggle img"
    assert_equal original_id, @host.reload.profile_photo.blob.id
  end

  test "keeps the previous profile photo and profile fields when storage rejects the replacement" do
    sign_in @host
    patch host_profile_path, params: { user: { profile_photo_upload: png_upload } }
    original = @host.reload.profile_photo.blob
    storage = original.service
    upload = storage.method(:upload)
    storage.define_singleton_method(:upload) { |*| raise ActiveStorage::IntegrityError }

    assert_no_difference "ActiveStorage::Blob.count" do
      patch host_profile_path, params: { user: { profile_photo_upload: png_upload, name: "Updated Host" } }
    end

    assert_response :unprocessable_entity
    assert_select "[role=alert] li", text: "Profile photo could not be uploaded. Please try again."
    assert_equal original.id, @host.reload.profile_photo.blob.id
    assert original.service.exist?(original.key)
    assert_equal "Ana Host", @host.name
  ensure
    storage.define_singleton_method(:upload, upload) if upload
  end

  private

  def pdf_upload
    file = Tempfile.new(%w[documento .pdf])
    file.write("%PDF-1.4\n1 0 obj << /Type /Catalog >> endobj\ntrailer << /Root 1 0 R >>\n%%EOF\n")
    file.rewind
    Rack::Test::UploadedFile.new(file.path, "application/pdf")
  end

  def png_upload
    Rack::Test::UploadedFile.new(Rails.root.join("public/icon-32.png"), "image/png")
  end

  # Texto puro com nome e tipo declarados de PNG: só a leitura do conteúdo revela o disfarce.
  def fake_png_upload
    file = Tempfile.new(%w[passaporte .png])
    file.write("isto não é uma imagem")
    file.rewind
    Rack::Test::UploadedFile.new(file.path, "image/png")
  end
end
