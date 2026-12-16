require "test_helper"
require_relative "../support/job_board_test_helpers"

# QA-01: acesso e admin. Cada teste cobre um item do aceite do card.
class QaAccessTest < ActionDispatch::IntegrationTest
  include JobBoardTestHelpers

  PRIVATE_ADDRESS = "742 Private Lane".freeze
  PRIVATE_ACCESS = "Gate code 9911".freeze
  PORTALS = %w[host cleaner admin].freeze

  setup do
    @host_a = create_user(:host, "host-a@example.test", name: "Ana Host")
    @host_b = create_user(:host, "host-b@example.test", name: "Bruno Host")
    @cleaner = create_user(:cleaner, "cleaner@example.test", name: "Caio Cleaner", price_per_cleaning: 95)
    @other_cleaner = create_user(:cleaner, "other-cleaner@example.test", name: "Olga Cleaner", price_per_cleaning: 90)
    @property_a = create_property(@host_a, name: "Ana Studio", address: "1 Ana Street")
    @property_b = create_property(@host_b, name: "Bruno Villa", address: PRIVATE_ADDRESS,
                                           access_instructions: PRIVATE_ACCESS)
    @starts_at = 3.days.from_now.change(hour: 11, min: 0)
    [@cleaner, @other_cleaner].each do |cleaner|
      (0..6).each { |wday| create_availability(cleaner, wday) }
    end
  end

  # --- Host A não acessa propriedade do host B ---------------------------------

  test "host A gets not found on every page and action of host B's property, booking and job" do
    booking = request_b_booking(@starts_at)
    job_post = b_job_post(@starts_at + 1.day)
    application = JobApplication.submit!(job_post: job_post, cleaner: @cleaner, proposed_price: 90)

    host_b_requests(booking, job_post, application).each do |verb, path, params|
      sign_in @host_a
      public_send(verb, path, params: params)

      assert_response :not_found, "#{verb.upcase} #{path}"
      assert_no_private_data "#{verb.upcase} #{path}"
    end

    assert_equal "Bruno Villa", @property_b.reload.name
    assert booking.reload.pending?
    assert job_post.reload.open?
    assert application.reload.pending?
    assert_equal 1, @property_b.bookings.count
  end

  test "host A's lists and forms never show host B's property" do
    request_b_booking(@starts_at)
    b_job_post(@starts_at + 1.day)
    sign_in @host_a

    [host_properties_path, host_bookings_path, host_job_posts_path, new_host_job_post_path,
     new_host_property_booking_path(@property_a)].each do |path|
      get path

      assert_response :success, path
      assert_not_includes response.body, "Bruno Villa", path
      assert_no_private_data path
    end
  end

  test "host A cannot post a job or a booking on host B's property" do
    sign_in @host_a

    assert_no_difference -> { JobPost.count } do
      post host_job_posts_path, params: {
        job_post: { property_id: @property_b.id, starts_at: @starts_at.iso8601,
                    ends_at: (@starts_at + 2.hours).iso8601, suggested_price: 100 }
      }
    end
    assert_no_private_data "job post on a foreign property"

    sign_in @host_a
    assert_no_difference -> { Booking.where(property: @property_b).count } do
      post host_property_bookings_path(@property_a), params: {
        booking: { property_id: @property_b.id, cleaner_id: @cleaner.id,
                   starts_at: @starts_at.iso8601, ends_at: (@starts_at + 2.hours).iso8601 }
      }
    end
  end

  # --- Host e cleaner não entram em /admin --------------------------------------

  test "every admin route sends host and cleaner away" do
    booking = request_b_booking(@starts_at)

    [@host_a, @cleaner].each do |user|
      portal_requests("admin").each do |verb, path, controller|
        sign_in user
        public_send(verb, path)

        assert_blocked controller, "#{user.role} #{verb.upcase} #{path}"
        assert_no_private_data "#{user.role} #{verb.upcase} #{path}"
      end
    end

    assert booking.reload.pending?
  end

  test "every portal route asks visitors to log in" do
    PORTALS.each do |portal|
      portal_requests(portal).each do |verb, path, controller|
        public_send(verb, path)

        if controller_exists?(controller)
          assert_redirected_to new_user_session_path, "#{verb.upcase} #{path}"
        else
          assert_response :not_found, "#{verb.upcase} #{path}"
        end
      end
    end
  end

  test "host cannot use the cleaner portal and cleaner cannot use the host portal" do
    { @host_a => "cleaner", @cleaner => "host" }.each do |user, portal|
      portal_requests(portal).each do |verb, path, _controller|
        sign_in user
        public_send(verb, path)

        assert_redirected_to root_path, "#{user.role} #{verb.upcase} #{path}"
      end
    end
  end

  test "nobody can turn their own account into an admin" do
    assert_no_difference("User.count") do
      post user_registration_path, params: {
        user: { email: "sneaky@example.test", password: "password", password_confirmation: "password", role: "admin" }
      }
    end
    sign_out :user

    sign_in @host_a
    patch user_registration_path, params: { user: { role: "admin", current_password: "password" } }
    assert @host_a.reload.host?
    sign_out :user

    sign_in @cleaner
    patch cleaner_profile_path, params: { user: { name: "Caio", role: "admin", active: false } }
    patch cleaner_plan_path, params: { user: { payout_plan: "plus", role: "admin" } }
    assert @cleaner.reload.cleaner?
    assert @cleaner.active?
  end

  # --- Cleaner só vê endereço e acesso depois do aceite --------------------------

  test "the assigned cleaner sees address and access only while the booking is accepted, in progress or completed" do
    booking = request_b_booking(@starts_at)
    sign_in @cleaner

    assert_locked_for_cleaner booking, "pending"

    booking.accept!
    assert_unlocked_for_cleaner booking, "accepted"

    start_on_scheduled_day(booking)
    assert_unlocked_for_cleaner booking, "in progress"

    booking.tasks.each(&:complete!)
    booking.complete!
    assert_unlocked_for_cleaner booking, "completed"
  end

  test "address and access stay hidden after a decline and are hidden again after a cancellation" do
    declined = request_b_booking(@starts_at)
    cancelled = request_b_booking(@starts_at + 1.day)
    declined.decline!
    cancelled.accept!
    cancelled.cancel!
    sign_in @cleaner

    assert_locked_for_cleaner declined, "declined"
    assert_locked_for_cleaner cancelled, "cancelled after acceptance"
  end

  test "a cleaner who is not assigned never reaches an accepted booking" do
    booking = request_b_booking(@starts_at)
    booking.accept!

    [[:get, cleaner_booking_path(booking)], [:patch, start_cleaner_booking_path(booking)]].each do |verb, path|
      sign_in @other_cleaner
      public_send(verb, path)

      assert_response :not_found, "#{verb.upcase} #{path}"
      assert_no_private_data "#{verb.upcase} #{path}"
    end

    sign_in @other_cleaner
    get cleaner_bookings_path
    assert_no_private_data "another cleaner's overview"
    assert booking.reload.accepted?
  end

  test "the job board keeps address and access hidden until the host hires" do
    job_post = b_job_post(@starts_at)
    sign_in @cleaner

    [cleaner_jobs_path, cleaner_job_path(job_post)].each do |path|
      get path
      assert_response :success, path
      assert_no_private_data path
    end

    post apply_cleaner_job_path(job_post), params: { job_application: { proposed_price: 90 } }
    get cleaner_job_path(job_post)
    assert_no_private_data "job details after applying"

    booking = job_post.hire!(job_post.job_applications.find_by!(cleaner: @cleaner))
    assert_unlocked_for_cleaner booking, "hired through the job board"
  end

  # --- Bugs encontrados no QA ---------------------------------------------------

  test "removing an account that has cleanings is refused without an error page" do
    booking = request_b_booking(@starts_at)

    [@cleaner, @host_b].each do |user|
      sign_in user
      delete user_registration_path

      path = user.host? ? edit_host_profile_path(anchor: "account") : edit_cleaner_profile_path(anchor: "account")
      assert_redirected_to path, user.role
      follow_redirect!
      assert_select ".alert", text: /cannot be removed/
      assert User.exists?(user.id), user.role
      sign_out :user
    end

    assert Booking.exists?(booking.id)
    assert Property.exists?(@property_b.id)
  end

  test "an account without cleanings can still be removed" do
    sign_in @other_cleaner

    assert_difference -> { User.count }, -1 do
      delete user_registration_path
    end
  end

  private

  def request_b_booking(starts_at)
    request_booking(host: @host_b, cleaner: @cleaner, property: @property_b,
                    starts_at: starts_at, ends_at: starts_at + 2.hours)
  end

  def b_job_post(starts_at)
    JobPost.create!(property: @property_b, starts_at: starts_at, ends_at: starts_at + 2.hours, suggested_price: 100)
  end

  def host_b_requests(booking, job_post, application)
    update = { property: { name: "Taken over" } }
    [
      [:get, edit_host_property_path(@property_b), {}],
      [:patch, host_property_path(@property_b), update],
      [:delete, host_property_path(@property_b), {}],
      [:get, new_host_property_booking_path(@property_b), {}],
      [:post, host_property_bookings_path(@property_b), { booking: { cleaner_id: @other_cleaner.id } }],
      [:get, new_host_property_booking_path(@property_a), { search_property_id: @property_b.id }],
      [:get, host_booking_path(booking), {}],
      [:patch, cancel_host_booking_path(booking), {}],
      [:get, host_job_post_path(job_post), {}],
      [:patch, cancel_host_job_post_path(job_post), {}],
      [:patch, hire_application_host_job_post_path(job_post, application_id: application.id), {}]
    ]
  end

  # Todas as rotas de um portal, com 0 no lugar dos ids: o bloqueio por perfil vem antes da busca.
  def portal_requests(portal)
    Rails.application.routes.routes.filter_map do |route|
      controller = route.defaults[:controller].to_s
      next unless controller.start_with?("#{portal}/")

      verb = route.verb.downcase.to_sym
      path = route.path.spec.to_s.sub("(.:format)", "").gsub(/:\w+/, "0")
      [verb, path, controller]
    end.uniq
  end

  def controller_exists?(controller)
    "#{controller}_controller".camelize.safe_constantize.present?
  end

  # Rota de admin cujo controller ainda não existe responde 404 para qualquer pessoa.
  def assert_blocked(controller, label)
    if controller_exists?(controller)
      assert_redirected_to root_path, label
    else
      assert_response :not_found, label
    end
  end

  def assert_no_private_data(label)
    assert_not_includes response.body, PRIVATE_ADDRESS, "address leaked: #{label}"
    assert_not_includes response.body, PRIVATE_ACCESS, "access instructions leaked: #{label}"
  end

  def assert_locked_for_cleaner(booking, label)
    [cleaner_booking_path(booking), cleaner_bookings_path].each do |path|
      get path
      assert_response :success, "#{label}: #{path}"
      assert_no_private_data "#{label}: #{path}"
    end
  end

  def assert_unlocked_for_cleaner(booking, label)
    get cleaner_booking_path(booking)

    assert_response :success, label
    assert_includes response.body, PRIVATE_ADDRESS, "address missing: #{label}"
    assert_includes response.body, PRIVATE_ACCESS, "access instructions missing: #{label}"
  end
end
