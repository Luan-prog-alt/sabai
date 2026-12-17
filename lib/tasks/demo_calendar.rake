namespace :demo do
  desc "Preview DEMO-CAL-01 (SABAI_DEMO_CALENDAR_APPLY=DEMO-CAL-01 to write)"
  task calendar: :environment do
    confirmation = ENV.fetch("SABAI_DEMO_CALENDAR_APPLY", nil)
    if confirmation == DemoCalendarDataset::Replacement::CONFIRMATION
      LocalDemoDatabase.run(confirmation, apply: true) { DemoCalendarDataset::Replacement.correct_existing! }
      next
    end

    if confirmation.present? && confirmation != DemoCalendarDataset::LABEL
      abort "Use SABAI_DEMO_CALENDAR_APPLY=DEMO-CAL-01 to apply the dataset."
    end

    apply = confirmation == DemoCalendarDataset::LABEL
    LocalDemoDatabase.run(DemoCalendarDataset::LABEL, apply: apply) { DemoCalendarDataset.new.run(apply: apply) }
  rescue ArgumentError, DemoCalendarDataset::Conflict, ActiveRecord::RecordInvalid,
         ActiveRecord::RecordNotFound, Booking::InvalidTransition => e
    abort e.message
  end
end
