# Estimativa do repasse ao cleaner, só para exibir na tela. No MVP o Sabai não
# cobra nem transfere nada. Os percentuais são de exemplo e ficam todos aqui.
class PayoutEstimate
  PLATFORM_RATE = BigDecimal("0.08")
  INFRASTRUCTURE_RATE = BigDecimal("0.02")
  TRANSACTION_RATE = BigDecimal("0.035")

  PLANS = {
    "standard" => { name: "Standard", extra_rate: BigDecimal("0"), featured: false,
                    payout: "30 days after the cleaning" },
    "plus" => { name: "Plus", extra_rate: BigDecimal("0.04"), featured: true,
                payout: "1 business day after the cleaning" }
  }.freeze

  Line = Struct.new(:label, :rate, :amount)

  attr_reader :price, :plan_key

  def initialize(price:, plan:)
    @price = BigDecimal(price.to_s)
    @plan_key = PLANS.key?(plan.to_s) ? plan.to_s : "standard"
  end

  def plan
    PLANS.fetch(plan_key)
  end

  def lines
    rows = [
      ["Platform fee", PLATFORM_RATE],
      ["Infrastructure", INFRASTRUCTURE_RATE],
      ["Transaction fee", TRANSACTION_RATE]
    ]
    rows << ["Early payout and featured badge", plan[:extra_rate]] if plan[:extra_rate].positive?
    rows.map { |label, rate| Line.new(label, rate, (price * rate).round(2)) }
  end

  def total_rate
    lines.sum(&:rate)
  end

  def total_fees
    lines.sum(&:amount)
  end

  def net
    price - total_fees
  end
end
