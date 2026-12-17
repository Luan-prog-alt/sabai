require "test_helper"

class DemoDatabaseReadinessTest < ActiveSupport::TestCase
  setup do
    url = "postgresql://user:fixture@db.example.test/sabai"
    @config = ActiveRecord::DatabaseConfigurations::UrlConfig.new("production", "primary", url)
    @env = {
      "DATABASE_URL" => url, "SABAI_HEROKU_DATABASE_SHA256" => Digest::SHA256.hexdigest(url),
      "SABAI_HEROKU_APP" => "sabai", "HEROKU_APP_NAME" => "sabai", "DYNO" => "run.123"
    }
  end

  test "production preview needs the independently pinned primary database and one-off dyno" do
    assert_nil verify("REV-02", apply: false)
    assert_nil verify("DEMO-CAL-01.3", apply: false, env: @env.except("HEROKU_APP_NAME"))

    %w[SABAI_HEROKU_APP HEROKU_APP_NAME DYNO SABAI_HEROKU_DATABASE_SHA256 DATABASE_URL].each do |key|
      assert_raises(ArgumentError) { verify("REV-02", apply: false, env: @env.merge(key => "wrong")) }
    end
  end

  test "production writes require a confirmation value specific to the selected dataset" do
    confirmation = @env.merge("SABAI_PRODUCTION_DATASET_APPLY" => "sabai:REV-02")
    assert_nil verify("REV-02", apply: true, env: confirmation)
    assert_raises(ArgumentError) { verify("REV-02", apply: true) }
    assert_raises(ArgumentError) { verify("REV-02", apply: true, env: confirmation.except("HEROKU_APP_NAME")) }
    assert_raises(ArgumentError) { verify("DEMO-CAL-01.3", apply: true, env: confirmation) }
  end

  test "test databases cannot be treated as local development" do
    assert_raises(ArgumentError) { LocalDemoDatabase.verify!("DEMO-CAL-01.3") }
  end

  private

  def verify(dataset, apply:, env: @env)
    LocalDemoDatabase.verify_heroku_configuration!(dataset, apply: apply, config: @config, env: env)
  end
end
