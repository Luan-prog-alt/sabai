require "test_helper"

class PayoutEstimateTest < ActiveSupport::TestCase
  test "the standard plan deducts platform, infrastructure and transaction fees" do
    estimate = PayoutEstimate.new(price: 100, plan: "standard")

    assert_equal ["Platform fee", "Infrastructure", "Transaction fee"], estimate.lines.map(&:label)
    assert_equal BigDecimal("13.5"), estimate.total_fees
    assert_equal BigDecimal("86.5"), estimate.net
  end

  test "the plus plan adds the early payout and featured badge fee" do
    estimate = PayoutEstimate.new(price: 100, plan: "plus")

    assert_equal 4, estimate.lines.size
    assert_equal BigDecimal("82.5"), estimate.net
    assert estimate.plan[:featured]
  end

  test "amounts are rounded to cents and still add up" do
    estimate = PayoutEstimate.new(price: 95, plan: "plus")

    assert_equal BigDecimal("78.37"), estimate.net
    assert_equal estimate.price, estimate.net + estimate.total_fees
  end

  test "an unknown plan falls back to standard" do
    assert_equal "standard", PayoutEstimate.new(price: 100, plan: "gold").plan_key
  end
end
