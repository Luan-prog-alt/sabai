# Scheduled times are stored as entered, so a displayed 14:00 is stored as 14:00 UTC.
# Compare those values with the local clock encoded in the same way.
module ScheduleClock
  def self.now(at: Time.current)
    local = at.in_time_zone(Rails.configuration.x.schedule_time_zone)
    Time.zone.local(local.year, local.month, local.day, local.hour, local.min, local.sec + local.subsec)
  end

  def self.instant(scheduled_time)
    zone = Time.find_zone!(Rails.configuration.x.schedule_time_zone)
    zone.local(
      scheduled_time.year, scheduled_time.month, scheduled_time.day,
      scheduled_time.hour, scheduled_time.min, scheduled_time.sec + scheduled_time.subsec
    )
  end

  def self.today
    now.to_date
  end

  def self.latest(now: self.now)
    now + Rails.configuration.x.schedule_max_advance
  end
end
