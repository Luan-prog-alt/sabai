namespace :demo do
  desc "Preview REV-02 on the verified database (SABAI_DEMO_REVIEWS_APPLY=REV-02 to write)"
  task reviews: :environment do
    confirmation = ENV.fetch("SABAI_DEMO_REVIEWS_APPLY", nil)
    if confirmation.present? && confirmation != "REV-02"
      abort "Use SABAI_DEMO_REVIEWS_APPLY=REV-02 to apply the dataset."
    end

    apply = confirmation == "REV-02"
    LocalDemoDatabase.run("REV-02", apply: apply) { DemoReviewDataset.new.run(apply: apply) }
  rescue ArgumentError => e
    abort e.message
  end
end
