require "test_helper"
require_relative "../support/job_board_test_helpers"
require_relative "../support/area_test_helpers"
require_relative "../support/rating_test_helpers"

class JobBoardTest < ActionDispatch::IntegrationTest
  include JobBoardTestHelpers
  include AreaTestHelpers
  include RatingTestHelpers

  setup { setup_job_board }

  test "a host posts a job and sees it on the job board" do
    sign_in @host

    post host_job_posts_path, params: { job_post: {
      property_id: @property.id, starts_at: @starts_at.iso8601, ends_at: (@starts_at + 2.hours).iso8601,
      suggested_price: 100, note: "Bring linen."
    } }

    job_post = JobPost.sole
    assert_redirected_to checkout_host_job_post_path(job_post)
    assert job_post.awaiting_payment?
    patch pay_host_job_post_path(job_post)
    assert_redirected_to host_job_post_path(job_post)
    assert job_post.reload.open?
    get host_job_posts_path
    assert_select "#job-posts tbody tr", count: 1
    assert_select "#job-posts td", text: "Sunset Loft"
  end

  test "a host cannot post a job in the past or more than 12 months ahead, and the form shows the limits" do
    sign_in @host

    get new_host_job_post_path
    assert_select "input#job_post_starts_at[min][max]"
    assert_select "input#job_post_ends_at[min][max]"

    assert_no_difference "JobPost.count" do
      post host_job_posts_path, params: { job_post: { property_id: @property.id, starts_at: 1.hour.ago,
                                                      ends_at: 1.hour.from_now, suggested_price: 100 } }
    end
    assert_response :unprocessable_entity
    assert_includes response.body, "Starts at can&#39;t be in the past"
  end

  test "a job nobody was hired for closes once its time has passed, and can no longer be hired" do
    job_post = create_job_post
    application = apply_to(job_post, @cleaner, 95)
    sign_in @host

    travel_to(@starts_at + 1.minute) do
      assert_no_difference "Booking.count" do
        patch hire_application_host_job_post_path(job_post, application_id: application.id)
      end

      assert_redirected_to host_job_post_path(job_post)
      assert_equal "This job is no longer open", flash[:alert]
      assert job_post.reload.cancelled?
      assert application.reload.rejected?
    end
  end

  test "a host cannot post a job for a property of another host" do
    other_property = create_property(create_user(:host, "other-host@example.test"), name: "Not mine")
    sign_in @host

    post host_job_posts_path, params: { job_post: {
      property_id: other_property.id, starts_at: @starts_at.iso8601, ends_at: (@starts_at + 2.hours).iso8601,
      suggested_price: 100
    } }

    assert_response :unprocessable_entity
    assert_equal 0, JobPost.count
  end

  test "find jobs lists what fits the cleaner without the name, address or access of the property" do
    job_post = create_job_post
    sign_in @cleaner

    get cleaner_jobs_path

    assert_response :success
    assert_select "#open-jobs article", count: 1
    assert_select "#open-jobs h3", text: "2 bedrooms in Downtown"
    assert_select "a[href=?]", cleaner_job_path(job_post)
    assert_private_details_hidden
  end

  test "find jobs keeps a job while the cleaner only has a pending request, and hides it once confirmed" do
    job_post = create_job_post
    other_property = create_property(@host, name: "Other apartment")
    request = request_booking(host: @host, cleaner: @cleaner, property: other_property,
                              starts_at: @starts_at, ends_at: @starts_at + 2.hours)
    sign_in @cleaner

    get cleaner_jobs_path
    assert_select "a[href=?]", cleaner_job_path(job_post)

    request.accept!
    get cleaner_jobs_path
    assert_select "a[href=?]", cleaner_job_path(job_post), count: 0
  end

  test "host search lists a cleaner with a pending request, and drops them once the time is confirmed" do
    other_property = create_property(@host, name: "Other apartment")
    request = request_booking(host: @host, cleaner: @cleaner, property: other_property,
                              starts_at: @starts_at, ends_at: @starts_at + 2.hours)
    period = { starts_at: @starts_at.iso8601, ends_at: (@starts_at + 2.hours).iso8601 }
    sign_in @host

    get new_host_property_booking_path(@property), params: period
    assert_select "input[type=radio][aria-label=?]", "Select Caio Cleaner"

    request.accept!
    get new_host_property_booking_path(@property), params: period
    assert_select "input[type=radio][aria-label=?]", "Select Caio Cleaner", count: 0
    assert_select "input[type=radio][aria-label=?]", "Select Rita Rival"
  end

  test "the cleaner sees a rounded distance to the job, and never the coordinates" do
    job_post = create_job_post
    place(@property, LEBLON)
    place(@cleaner, COPACABANA)
    sign_in @cleaner

    get cleaner_jobs_path
    assert_select "#open-jobs .job-distance", text: /≈ 4 km away/
    assert_no_coordinates

    get cleaner_job_path(job_post)
    assert_select "#job-details .job-distance", text: "≈ 4 km away"
    assert_no_coordinates
    assert_private_details_hidden
  end

  test "a job in the cleaner's own area says so, and a job without a known point shows no distance" do
    job_post = create_job_post
    place(@cleaner, LEBLON)
    sign_in @cleaner

    get cleaner_job_path(job_post)
    assert_select ".job-distance", count: 0

    place(@property, LEBLON)
    get cleaner_job_path(job_post)
    assert_select "#job-details .job-distance", text: "Same area"
  end

  test "the host sees how far each applicant is, and never the coordinates" do
    job_post = create_job_post
    place(@property, LEBLON)
    place(@cleaner, COPACABANA)
    apply_to(job_post, @cleaner, 95)
    apply_to(job_post, @rival, 120)
    sign_in @host

    get host_job_post_path(job_post)

    assert_select "#applicants li", count: 2
    assert_select "#applicants .job-distance", count: 1, text: /≈ 4 km away/
    assert_no_coordinates
  end

  test "the host sees the average rating of each applicant, and nothing for one never reviewed" do
    create_availability(@cleaner, (@starts_at + 1.day).wday)
    [5, 4].each { |rating| review_a_cleaning(@cleaner, rating) }
    job_post = create_job_post
    apply_to(job_post, @cleaner, 90)
    apply_to(job_post, @rival, 120)
    sign_in @host

    get host_job_post_path(job_post)

    assert_select "#applicants .job-rating", count: 1, text: /4\.5 \(2 reviews\)/
    assert_select "#applicants li", text: /Caio Cleaner.*4\.5 \(2 reviews\)/m
  end

  test "find jobs lists the closest job first and leaves a job without a known distance for last" do
    far = create_job_post(property: place(create_property(@host, neighborhood: "Copacabana"), COPACABANA))
    unknown = create_job_post(property: create_property(@host, neighborhood: "Unmapped", check_out_minute: 8 * 60), starts_at: @starts_at - 2.hours,
                              ends_at: @starts_at)
    near = create_job_post(starts_at: @starts_at + 3.hours, ends_at: @starts_at + 5.hours)
    place(@property, LEBLON)
    @cleaner.update!(neighborhoods: "Leblon, Ipanema")
    place(@cleaner, LEBLON)
    sign_in @cleaner

    get cleaner_jobs_path

    assert_equal [near, far, unknown].map { |job| cleaner_job_path(job) }, open_job_links
    assert_select "#open-jobs-order", text: "Closest to Leblon first"
  end

  test "find jobs keeps the order by date when the cleaner has no known area" do
    later = create_job_post(starts_at: @starts_at + 3.hours, ends_at: @starts_at + 5.hours)
    sooner = create_job_post
    place(@property, LEBLON)
    sign_in @cleaner

    get cleaner_jobs_path

    assert_equal [sooner, later].map { |job| cleaner_job_path(job) }, open_job_links
    assert_select "#open-jobs-order", count: 0
  end

  test "find jobs hides jobs outside the cleaner's availability" do
    job_post = create_job_post
    sign_in create_user(:cleaner, "busy@example.test")

    get cleaner_jobs_path

    assert_select "#open-jobs", count: 0
    assert_select ".sabai-empty", text: /No open jobs fit your availability/
    assert_select "a[href=?]", cleaner_job_path(job_post), count: 0
  end

  test "an incomplete cleaner without availability can browse only public upcoming jobs" do
    @cleaner.update!(neighborhoods: nil)
    @cleaner.availabilities.destroy_all
    open_job = create_job_post
    closed = create_job_post
    closed.cancel!
    expired = create_job_post(starts_at: @starts_at - 1.day, ends_at: @starts_at - 1.day + 2.hours)
    sign_in @cleaner

    travel_to(expired.starts_at + 1.minute) do
      get cleaner_jobs_path
      assert_equal [cleaner_job_path(open_job)], open_job_links
      assert_private_details_hidden

      get cleaner_job_path(open_job)
      assert_response :success
      assert_private_details_hidden

      [closed, expired].each do |job|
        sign_in @cleaner
        get cleaner_job_path(job)
        assert_response :not_found
      end
    end
  end

  test "job details show the payout estimate and keep the address private" do
    job_post = create_job_post
    sign_in @cleaner

    get cleaner_job_path(job_post)

    assert_response :success
    assert_select "#job-details dd", text: "$100.00"
    assert_select ".payout-net", text: "$86.50"
    assert_select "form[action=?]", apply_cleaner_job_path(job_post)
    assert_private_details_hidden
  end

  test "a cleaner applies, withdraws and applies again" do
    job_post = create_job_post
    sign_in @cleaner

    post apply_cleaner_job_path(job_post), params: { job_application: { proposed_price: 90, message: "Hi" } }
    assert_redirected_to cleaner_job_path(job_post)
    assert job_post.job_applications.sole.pending?
    assert_application_status(job_post, "Awaiting host approval", section: "open-jobs")
    assert_select "form[action=?]", apply_cleaner_job_path(job_post), count: 0
    assert_select "form[action=?]", withdraw_cleaner_job_path(job_post)

    patch withdraw_cleaner_job_path(job_post)
    assert job_post.job_applications.sole.withdrawn?
    assert_application_status(job_post, "Application withdrawn", section: "open-jobs")
    assert_select "form[action=?]", apply_cleaner_job_path(job_post)

    assert_no_difference "JobApplication.count" do
      post apply_cleaner_job_path(job_post), params: { job_application: { proposed_price: 85 } }
    end
    assert_equal 85, job_post.job_applications.sole.proposed_price
    follow_redirect!
    assert_select "#job-application", text: /You applied with\s+\$85\.00/
  end

  test "a direct duplicate application keeps the original offer" do
    job_post = create_job_post
    application = apply_to(job_post, @cleaner, 90)
    sign_in @cleaner

    assert_no_difference "JobApplication.count" do
      post apply_cleaner_job_path(job_post), params: { job_application: { proposed_price: 85, message: "Duplicate" } }
    end

    assert_redirected_to cleaner_job_path(job_post)
    assert_equal "You have already applied to this job", flash[:alert]
    assert_equal ["pending", 90, nil], application.reload.values_at(:status, :proposed_price, :message)
  end

  test "the board and job details show only the signed-in cleaner's own application" do
    job_post = create_job_post
    apply_to(job_post, @rival, 120)
    sign_in @cleaner

    get cleaner_jobs_path
    assert_select "#open-jobs a[href=?]", cleaner_job_path(job_post)
    assert_select ".job-application-status", count: 0

    get cleaner_job_path(job_post)
    assert_select ".job-application-status", count: 0
    assert_select "form[action=?]", apply_cleaner_job_path(job_post)
  end

  test "open job details link to profile requirements until the cleaner can apply" do
    job = create_job_post
    @cleaner.update!(neighborhoods: nil)
    sign_in @cleaner

    get cleaner_job_path(job)
    assert_select "#job-application form", count: 0
    assert_select "#job-application p", text: /price per cleaning greater than zero and add at least one neighborhood/
    assert_select "#job-application a[href=?]", edit_cleaner_profile_path, text: "My profile"

    @cleaner.update!(neighborhoods: "Lapa")
    get cleaner_job_path(job)
    assert_select "#job-application form[action=?]", apply_cleaner_job_path(job)
    assert_select "#job-application a[href=?]", edit_cleaner_profile_path, count: 0
  end

  test "direct requests cannot create or reopen applications with an incomplete cleaner profile" do
    previous_job = create_job_post
    application = apply_to(previous_job, @cleaner, 90)
    new_job = create_job_post
    @cleaner.update!(price_per_cleaning: 0)
    sign_in @cleaner

    get cleaner_job_path(previous_job)
    assert_select "#job-application form[action=?]", withdraw_cleaner_job_path(previous_job)
    patch withdraw_cleaner_job_path(previous_job)
    assert_predicate application.reload, :withdrawn?

    get cleaner_job_path(previous_job)
    assert_select "#job-application form", count: 0
    assert_select "#job-application a[href=?]", edit_cleaner_profile_path

    [new_job, previous_job].each do |job|
      assert_no_difference("JobApplication.count") do
        post apply_cleaner_job_path(job), params: { job_application: { proposed_price: 105 } }
      end
      assert_redirected_to cleaner_job_path(job)
      assert_includes flash[:alert], "must have a complete professional profile"
    end
    assert_predicate application.reload, :withdrawn?
    assert_equal 90, application.proposed_price
  end

  test "the host sees applicants with the featured one first and hires one" do
    job_post = create_job_post
    apply_to(job_post, @cleaner, 90)
    @rival.update!(payout_plan: "plus")
    featured = apply_to(job_post, @rival, 120)
    sign_in @host

    get host_job_post_path(job_post)
    assert_select "#applicants li", count: 2
    assert_select "#applicants li:first-child", text: /Rita Rival.*Featured/m
    assert_select "#applicants li:first-child", text: /\$20\.00 above your suggestion/

    patch hire_application_host_job_post_path(job_post, application_id: featured.id)

    booking = Booking.sole
    assert_redirected_to host_booking_path(booking)
    assert booking.accepted?
    assert_equal 120, booking.price
    assert job_post.reload.filled?
  end

  test "after being hired the cleaner finds the cleaning with the address unlocked" do
    job_post = create_job_post
    apply_to(job_post, @rival, 120)
    job_post.hire!(apply_to(job_post, @cleaner, 90))
    sign_in @cleaner

    assert_application_status(job_post, "Application accepted", section: "past-applications")
    assert_select "a[href=?]", cleaner_booking_path(job_post.booking)

    get cleaner_booking_path(job_post.booking)
    assert_includes response.body, "100 Main Street"

    sign_out :user
    sign_in @rival
    assert_application_status(job_post, "Application rejected", section: "past-applications")
    assert_select "a[href=?]", cleaner_booking_path(job_post.booking), count: 0
    assert_select "form[action=?]", apply_cleaner_job_path(job_post), count: 0
    assert_private_details_hidden
  end

  test "hiring on a job that is already filled changes nothing" do
    job_post = create_job_post
    job_post.hire!(apply_to(job_post, @cleaner, 90))
    late = job_post.job_applications.create!(cleaner: @rival, proposed_price: 80, status: :rejected)
    sign_in @host

    patch hire_application_host_job_post_path(job_post, application_id: late.id)

    assert_redirected_to host_job_post_path(job_post)
    assert_equal 1, Booking.count
  end

  test "a host cancels an open job" do
    job_post = create_job_post
    sign_in @host

    patch cancel_host_job_post_path(job_post)

    assert_redirected_to host_job_posts_path
    assert job_post.reload.cancelled?
  end

  test "a cancelled job remains visible to its applicant with the recorded decision" do
    job_post = create_job_post
    apply_to(job_post, @cleaner, 90)
    job_post.cancel!
    sign_in @cleaner

    assert_application_status(job_post, "Application rejected", section: "past-applications")
    assert_select "#job-application form", count: 0
    assert_private_details_hidden

    sign_out :user
    sign_in @rival
    get cleaner_jobs_path
    assert_select "a[href=?]", cleaner_job_path(job_post), count: 0
  end

  test "a job that closes after its start time remains visible to its applicant" do
    job_post = create_job_post
    apply_to(job_post, @cleaner, 90)
    sign_in @cleaner

    travel_to(@starts_at + 1.minute) do
      assert_application_status(job_post, "Application rejected", section: "past-applications")
      assert job_post.reload.cancelled?
      assert_select "#job-application form", count: 0
    end
  end

  test "a host cannot open, cancel or hire on a job of another host" do
    job_post = create_job_post
    application = apply_to(job_post, @cleaner, 90)
    other_host = create_user(:host, "other-host@example.test")

    # Um 404 não grava a sessão no teste, então o login é refeito a cada pedido.
    sign_in other_host
    get host_job_post_path(job_post)
    assert_response :not_found
    sign_in other_host
    patch cancel_host_job_post_path(job_post)
    assert_response :not_found
    sign_in other_host
    patch hire_application_host_job_post_path(job_post, application_id: application.id)
    assert_response :not_found
    assert job_post.reload.open?
    assert_equal 0, Booking.count
  end

  test "each role stays on its side of the job board" do
    job_post = create_job_post

    sign_in @cleaner
    get host_job_posts_path
    assert_redirected_to root_path
    sign_out :user

    sign_in @host
    get cleaner_jobs_path
    assert_redirected_to root_path
    post apply_cleaner_job_path(job_post), params: { job_application: { proposed_price: 90 } }
    assert_redirected_to root_path
    assert_equal 0, JobApplication.count
  end

  test "a cleaner cannot open a closed job they never applied to" do
    job_post = create_job_post
    job_post.cancel!
    sign_in @cleaner

    get cleaner_job_path(job_post)

    assert_response :not_found
  end

  test "a cleaner switches to the plus plan and back" do
    sign_in @cleaner

    get edit_cleaner_plan_path
    assert_select "#plan-standard .payout-net", text: "$86.50"
    assert_select "#plan-plus .payout-net", text: "$82.50"

    patch cleaner_plan_path, params: { user: { payout_plan: "plus" } }
    assert_redirected_to edit_cleaner_plan_path
    assert @cleaner.reload.payout_plus?

    patch cleaner_plan_path, params: { user: { payout_plan: "gold" } }
    assert_response :unprocessable_entity
    assert @cleaner.reload.payout_plus?
  end

  test "a cleaner deactivated by the admin cannot apply and cannot be hired" do
    job_post = create_job_post
    application = apply_to(job_post, @cleaner, 100)
    @cleaner.update!(active: false)

    sign_in @cleaner
    assert_no_difference "JobApplication.count" do
      post apply_cleaner_job_path(create_job_post(starts_at: @starts_at + 3.hours, ends_at: @starts_at + 5.hours)),
           params: { job_application: { proposed_price: 100 } }
    end
    assert_redirected_to root_path

    assert_raises(ActiveRecord::RecordInvalid) { job_post.hire!(application) }
    assert job_post.reload.open?
    assert application.reload.pending?
  end

  test "the menus link to the job board" do
    sign_in @cleaner
    get cleaner_jobs_path
    assert_select ".sabai-sidebar a[href=?]", cleaner_jobs_path, text: /Find jobs/
    assert_select ".sabai-sidebar a[href=?]", edit_cleaner_plan_path
    sign_out :user

    sign_in @host
    get host_job_posts_path
    assert_select ".sabai-sidebar a[href=?]", host_job_posts_path, text: /Job board/
  end

  private

  def assert_application_status(job_post, label, section:)
    get cleaner_jobs_path
    assert_select "##{section} a[href=?]", cleaner_job_path(job_post)
    assert_select "##{section} .job-application-status", text: label, count: 1

    get cleaner_job_path(job_post)
    assert_response :success
    assert_select "#job-application .job-application-status", text: label, count: 1
  end

  def assert_private_details_hidden
    assert_not_includes response.body, "Sunset Loft"
    assert_not_includes response.body, "100 Main Street"
    assert_not_includes response.body, "Keypad code: 1234"
    assert_not_includes response.body, "Helena Host"
    assert_not_includes response.body, "host@example.test"
  end
  def open_job_links
    css_select("#open-jobs a.sabai-button").pluck(:href)
  end

  def assert_no_coordinates
    [*LEBLON, *COPACABANA].each { |value| assert_not_includes response.body, value.to_s }
  end

end
