namespace :demo do
  desc "Preview REV-02 on local development data (SABAI_DEMO_REVIEWS_APPLY=REV-02 to write)"
  task reviews: :environment do
    DemoReviewDataset.verify_local_database!
    confirmation = ENV.fetch("SABAI_DEMO_REVIEWS_APPLY", nil)
    if confirmation.present? && confirmation != "REV-02"
      abort "Use SABAI_DEMO_REVIEWS_APPLY=REV-02 to apply the dataset."
    end

    DemoReviewDataset.new.run(apply: confirmation == "REV-02")
  rescue ArgumentError => e
    abort e.message
  end
end
