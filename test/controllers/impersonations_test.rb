require "test_helper"
require_relative "../support/booking_test_helpers"

# O admin entra na conta de um host ou cleaner para testar: com rastro, prazo e volta.
class ImpersonationsTest < ActionDispatch::IntegrationTest
  include BookingTestHelpers

  setup do
    Observability::Collector.reset!
    @host = create_user(:host, "worn-host@example.test", name: "Wanda Host")
    @cleaner = create_user(:cleaner, "worn-cleaner@example.test")
    @admin = create_user(:admin, "acting-admin@example.test")
    @other_admin = create_user(:admin, "other-admin@example.test")
  end

  teardown { Observability::Collector.reset! }

  test "only an admin enters an account, and never the account of another admin" do
    post admin_impersonation_path, params: { impersonation: { email: @host.email } }
    assert_redirected_to new_user_session_path

    sign_in @cleaner
    post admin_impersonation_path, params: { impersonation: { email: @host.email } }
    assert_redirected_to root_path
    sign_out @cleaner

    sign_in @admin
    post admin_impersonation_path, params: { impersonation: { email: @other_admin.email } }
    assert_redirected_to root_path
    post admin_impersonation_path, params: { impersonation: { email: @admin.email } }
    assert_redirected_to root_path
    post admin_impersonation_path, params: { impersonation: { email: "nobody@example.test" } }
    assert_redirected_to admin_qa_path
    assert_equal 0, Impersonation.count
    get admin_root_path
    assert_response :success
  end

  test "the admin acts as the host, sees the banner, and comes back as admin with the entry recorded" do
    sign_in @admin
    assert_difference -> { Impersonation.count }, 1 do
      post admin_impersonation_path, params: { impersonation: { email: " Worn-Host@example.test " } }
    end
    assert_redirected_to host_bookings_path
    entry = Impersonation.last
    assert_equal [@admin, @host, nil], [entry.admin, entry.user, entry.ended_at]

    follow_redirect!
    assert_response :success
    assert_select "#impersonation-banner", text: /Testing as\s+Wanda Host\s+\(host\)/
    assert_select "#impersonation-banner form[action='#{impersonation_path}']"
    get admin_qa_path
    assert_redirected_to root_path

    delete impersonation_path
    assert_redirected_to admin_qa_path
    assert_not_nil entry.reload.ended_at
    follow_redirect!
    assert_response :success
    assert_select "#impersonation-banner", 0
    assert_select "#impersonations tbody tr", text: /acting-admin@example.test\s+worn-host@example.test\s+host/

    delete impersonation_path
    assert_redirected_to root_path
  end

  test "account settings stay with the owner and test traffic is not counted as page views" do
    sign_in @admin
    post admin_impersonation_path, params: { impersonation: { email: @cleaner.email } }
    assert_redirected_to cleaner_bookings_path
    get faq_path
    assert_response :success

    get edit_user_registration_path
    assert_redirected_to cleaner_bookings_path
    patch user_registration_path, params: { user: { email: "taken@example.test", current_password: "password" } }
    assert_redirected_to cleaner_bookings_path
    delete user_registration_path
    assert_redirected_to cleaner_bookings_path
    assert_equal "worn-cleaner@example.test", @cleaner.reload.email

    Observability::Flusher.flush!
    assert_empty MetricRollup.where(kind: "page_view").where.not(dimension: "visitor")

    delete destroy_user_session_path
    assert_not_nil Impersonation.last.ended_at
    get admin_root_path
    assert_redirected_to new_user_session_path
  end

  test "the test session ends by itself and a mark without an open entry signs the session out" do
    sign_in @admin
    post admin_impersonation_path, params: { impersonation: { email: @host.email } }
    entry = Impersonation.last

    travel Impersonation::DURATION + 1.minute do
      get host_bookings_path
      assert_redirected_to admin_qa_path
      assert_equal entry.expires_at.to_i, entry.reload.ended_at.to_i
      follow_redirect!
      assert_response :success
    end

    post admin_impersonation_path, params: { impersonation: { email: @host.email } }
    Impersonation.last.finish!
    get host_bookings_path
    assert_redirected_to new_user_session_path
    get host_bookings_path
    assert_redirected_to new_user_session_path
  end

  test "logout during a test signs out without touching the owner's remember me, even after the deadline" do
    @host.remember_me!
    sign_in @admin
    post admin_impersonation_path, params: { impersonation: { email: @host.email } }
    delete destroy_user_session_path
    assert_redirected_to new_user_session_path
    assert_not_nil @host.reload.remember_created_at
    assert_not_nil Impersonation.last.ended_at
    get admin_root_path
    assert_redirected_to new_user_session_path

    sign_in @admin
    post admin_impersonation_path, params: { impersonation: { email: @host.email } }
    travel Impersonation::DURATION + 1.hour do
      delete destroy_user_session_path
      assert_redirected_to new_user_session_path
      get admin_root_path
      assert_redirected_to new_user_session_path
    end
  end

  test "an old test cookie never comes back as admin: late, after a password change or without an admin" do
    sign_in @admin
    post admin_impersonation_path, params: { impersonation: { email: @host.email } }
    travel Impersonation::DURATION + Impersonation::RETURN_GRACE + 1.minute do
      get host_bookings_path
      assert_redirected_to new_user_session_path
      get admin_root_path
      assert_redirected_to new_user_session_path
    end

    sign_in @admin
    post admin_impersonation_path, params: { impersonation: { email: @host.email } }
    @admin.update!(password: "a-new-password")
    delete impersonation_path
    assert_redirected_to new_user_session_path
    get admin_root_path
    assert_redirected_to new_user_session_path

    sign_in @admin.reload
    post admin_impersonation_path, params: { impersonation: { email: @host.email } }
    @admin.update_column(:role, "host")
    get host_bookings_path
    assert_redirected_to new_user_session_path
    assert_not_nil Impersonation.last.ended_at
  end

  test "a deleted target account ends the test session and the sign in page keeps working" do
    sign_in @admin
    post admin_impersonation_path, params: { impersonation: { email: @host.email } }
    @host.destroy!
    get host_bookings_path
    assert_redirected_to new_user_session_path
    get new_user_session_path
    assert_response :success
    assert_not_nil Impersonation.last.ended_at
  end

  test "a malformed request is refused without an error" do
    sign_in @admin
    post admin_impersonation_path, params: { impersonation: "text" }
    assert_redirected_to admin_qa_path
  end

  test "an entry needs an admin and a host or cleaner" do
    assert Impersonation.new(admin: @admin, user: @host, started_at: Time.current).valid?
    assert_not Impersonation.new(admin: @host, user: @cleaner, started_at: Time.current).valid?
    assert_not Impersonation.new(admin: @admin, user: @other_admin, started_at: Time.current).valid?
    assert_not Impersonation.new(admin: @admin, started_at: Time.current).valid?

    entry = Impersonation.create!(admin: @admin, user: @host, started_at: Time.current)
    @host.destroy!
    assert_nil entry.reload.user
    assert_equal @admin, entry.admin
  end
end
