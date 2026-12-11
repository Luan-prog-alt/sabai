require "test_helper"
require_relative "../support/booking_test_helpers"

class SearchTest < ActiveSupport::TestCase
  include BookingTestHelpers

  setup do
    @host = create_user(:host, "search-host@example.test")
  end

  test "cleans the query and refuses the ones that are too short" do
    assert_equal "blue vacuum", Search.new(@host, "  blue \n vacuum ").query
    assert_equal Search::MAX_LENGTH, Search.new(@host, "a" * 500).query.length
    assert_equal "", Search.new(@host, nil).query
    assert_not Search.new(@host, "a").searchable?
    assert_empty Search.new(@host, "a").results
  end

  test "returns only the groups with results, each one capped" do
    (Search::LIMIT + 3).times { |index| create_property(@host, name: "Palm House #{index}") }
    results = Search.new(@host, "palm").results

    assert_equal [:properties], results.keys
    assert_equal Search::LIMIT, results[:properties].size
  end

  test "admins and people without a profile get nothing" do
    create_property(@host, name: "Palm House")
    admin = create_user(:admin, "search-admin@example.test")

    assert_not Search.new(admin, "palm").searchable?
    assert_empty Search.new(admin, "palm").results
  end

  test "never looks at private columns" do
    sql = Search.constants.filter_map { |name| Search.const_get(name) if name.end_with?("COLUMNS", "NAME") }.join(" ")

    %w[address access_instructions street postal_code latitude longitude email].each do |column|
      assert_not_includes sql, column
    end
  end
end
