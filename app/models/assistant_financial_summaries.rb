# Builds role-specific financial summaries from the requester's Pundit-scoped bookings.
module AssistantFinancialSummaries
  private

  def cleaning_expenses(route)
    financial_summary(route)
  end

  def earnings(route)
    financial_summary(route)
  end

  def financial_summary(route)
    timeframe = route.timeframe
    found = in_timeframe(timeframe)
    accepted = found.accepted.where(starts_at: now..)
    pending_count = found.pending.count
    prefix = user.host? ? "host_financial" : "cleaner_financial"
    lines = [copy(:"#{prefix}_completed", amount: money(found.completed.sum(:price))),
             copy(:"#{prefix}_accepted", count: accepted.count, amount: money(accepted.sum(:price))),
             copy(:"#{prefix}_pending", count: pending_count)]
    lines.shift if selection["projected"]
    title_key = user.host? ? :cleaning_expenses_title : :earnings_title

    period = timeframe == "upcoming" ? copy(:financial_upcoming_period) : timeframe_label(timeframe)
    build(copy(title_key, period: period), lines)
  end
end
