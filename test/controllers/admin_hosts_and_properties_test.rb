require "test_helper"
require_relative "../support/rating_test_helpers"

class AdminHostsAndPropertiesTest < ActionDispatch::IntegrationTest
  include RatingTestHelpers

  setup do
    @admin = create_user(:admin, "admin@example.test")
    @cleaner = create_rated_cleaner("Rita", ratings: [5])
    @busy_host = @rating_host
    @busy_property = @rating_property
    @busy_property.update!(name: "Busy Loft")
    @quiet_host = create_user(:host, "quiet@example.test", name: "Quiet Host")
    @quiet_property = create_property(@quiet_host, name: "Quiet Studio")
  end

  test "the admin sees every host with properties, bookings and completed cleanings" do
    sign_in @admin
    get admin_hosts_path

    assert_response :success
    assert_select "#hosts-count", text: "2 hosts"
    assert_select "##{dom_id(@busy_host)} td.text-end", count: 3 do |cells|
      assert_equal %w[1 1 1], cells.map { |cell| cell.text.strip }
    end
    assert_select "##{dom_id(@quiet_host)} td.text-end" do |cells|
      assert_equal %w[1 0 0], cells.map { |cell| cell.text.strip }
    end
    assert_select "##{dom_id(@cleaner)}", count: 0
  end

  test "the admin sees every property with its host and counts, without the address" do
    sign_in @admin
    get admin_properties_path

    assert_response :success
    assert_select "#properties-count", text: "2 properties"
    assert_select "##{dom_id(@busy_property)}", text: /Busy Loft.*#{@busy_host.email}/m
    assert_select "##{dom_id(@busy_property)} td.text-end" do |cells|
      assert_equal %w[1 1], cells.map { |cell| cell.text.strip }
    end
    assert_not_includes response.body, @busy_property.address
    assert_not_includes response.body, @busy_property.access_instructions.to_s.presence || "no-access-text"
  end

  test "the admin menu links to hosts and properties" do
    sign_in @admin
    get admin_hosts_path

    assert_select ".sabai-sidebar a[href=?]", admin_hosts_path
    assert_select ".sabai-sidebar a[href=?]", admin_properties_path
  end

  test "hosts and cleaners cannot open the panels" do
    [@quiet_host, @cleaner].each do |user|
      sign_in user
      [admin_hosts_path, admin_properties_path].each do |path|
        get path
        assert_redirected_to root_path, path
      end
      sign_out user
    end
  end
end
