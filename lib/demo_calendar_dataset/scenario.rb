class DemoCalendarDataset
  module Scenario
    # The date and time are Brasília wall-clock values, as in the calendar seed.
    CLEANINGS = [
      [:morning, 2, "10:00", :completed], [:afternoon, 4, "13:00", :completed],
      [:morning, 7, "11:00", :completed], [:live, 8, "11:30", :completed],
      [:annex, 11, "11:30", :completed], [:live, 14, "11:30", :completed], [:afternoon, 15, "11:00", :completed],
      [:morning, 18, "08:00", :accepted], [:afternoon, 18, "13:30", :accepted],
      [:morning, 20, "10:00", :accepted], [:live, 22, "11:30", :accepted],
      [:afternoon, 24, "10:00", :accepted], [:annex, 27, "11:30", :accepted], [:morning, 29, "10:00", :accepted]
    ].freeze

    JOBS = [
      [:morning, "11:00", "13:00", 145, "compatible morning alternative"],
      [:live, "16:00", "18:00", 165, "live hire"],
      [:busy, "13:30", "15:30", 155, "overlaps a confirmed cleaning"],
      [:outside, "16:00", "18:00", 170, "outside Fabio's service area"]
    ].freeze
  end
end
