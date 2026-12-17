namespace :demo do
  desc "Arm the verified demo turnover for a timed cancellation"
  task arm_cancellation: :environment do
    scenario = DemoCalendarDataset::TimedCancellation
    confirmation = ENV.fetch("SABAI_DEMO_TIMED_APPLY", nil)
    unless [scenario::CONFIRMATION, "#{scenario::CONFIRMATION}:REARM"].include?(confirmation)
      abort "Set SABAI_DEMO_TIMED_APPLY=#{scenario::CONFIRMATION} or add :REARM for another rehearsal."
    end

    delay = Integer(ENV.fetch("SABAI_DEMO_CANCELLATION_DELAY", scenario::DEFAULT_DELAY.to_s), 10)
    LocalDemoDatabase.run(scenario::CONFIRMATION, apply: true) do
      booking = scenario.arm!(delay: delay, rearm: confirmation.end_with?(":REARM"))
      puts "Armed verified booking ##{booking.id}. Dashboard delay: #{delay}s."
    end
  rescue ArgumentError, ActiveRecord::RecordNotFound, ActiveRecord::RecordInvalid,
         DemoCalendarDataset::Conflict, DemoCalendarDataset::TimedCancellation::Invalid => e
    abort e.message
  end
end
