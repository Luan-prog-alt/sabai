module LocalDemoDatabase
  def self.run(dataset, apply:)
    verify!(dataset, apply: apply)
    return yield if apply

    ActiveRecord::Base.transaction do
      ActiveRecord::Base.connection.execute("SET TRANSACTION READ ONLY")
      yield
    end
  end

  def self.verify!(dataset, apply: false)
    return verify_heroku!(dataset, apply: apply) if Rails.env.production?

    config = ActiveRecord::Base.connection_db_config
    host = config.configuration_hash[:host].presence || ENV.fetch("PGHOST", nil)
    local_socket = host.blank? || (host.start_with?("/") && !host.include?(","))
    deployment_or_service = ENV.values_at("DYNO", "HEROKU_APP_NAME", "PGHOSTADDR", "PGSERVICE").any?(&:present?)
    unless Rails.env.development? && config.database == "sabai_development" && local_socket && !deployment_or_service
      raise ArgumentError, "#{dataset} requires sabai_development on a local PostgreSQL socket."
    end

    ActiveRecord::Base.with_connection do |connection|
      unless connection.select_value("SELECT inet_server_addr() IS NULL AND current_database() = 'sabai_development'")
        raise ArgumentError, "#{dataset} could not verify the local database."
      end
    end
  end

  def self.verify_heroku!(dataset, apply:)
    config = ActiveRecord::Base.connection_db_config
    verify_heroku_configuration!(dataset, apply: apply, config: config, env: ENV)

    ActiveRecord::Base.with_connection do |connection|
      identity_matches = connection.select_value("SELECT current_database()") == config.database
      primary = connection.select_value("SELECT inet_server_addr() IS NOT NULL AND NOT pg_is_in_recovery()")
      raise ArgumentError, "#{dataset} could not verify the primary Heroku database." unless identity_matches && primary
    end
  end

  def self.verify_heroku_configuration!(dataset, apply:, config:, env:)
    url = env.fetch("DATABASE_URL", "")
    fingerprint = env.fetch("SABAI_HEROKU_DATABASE_SHA256", "")
    app = env.fetch("HEROKU_APP_NAME", "sabai")
    requested_app = env.fetch("SABAI_HEROKU_APP", nil)
    dyno = env.fetch("DYNO", "")
    socket_override = env.values_at("PGHOST", "PGHOSTADDR", "PGPORT", "PGDATABASE", "PGSERVICE").any?(&:present?)
    fingerprint_matches = fingerprint.present? &&
                          ActiveSupport::SecurityUtils.secure_compare(Digest::SHA256.hexdigest(url), fingerprint)
    host = config.configuration_hash[:host]
    valid = requested_app == "sabai" && app == "sabai" && dyno.match?(/\Arun\.\d+\z/) && !socket_override &&
            config.respond_to?(:url) && config.url == url && host.present? && !host.match?(%r{[/,]}) &&
            config.database.present? && fingerprint_matches
    raise ArgumentError, "#{dataset} requires the verified sabai one-off dyno and database fingerprint." unless valid

    verify_production_confirmation!(dataset, env) if apply
  end

  def self.verify_production_confirmation!(dataset, env)
    unless env.fetch("HEROKU_APP_NAME", nil) == "sabai"
      raise ArgumentError, "Production writes require Heroku runtime app metadata identifying sabai."
    end

    return if env.fetch("SABAI_PRODUCTION_DATASET_APPLY", nil) == "sabai:#{dataset}"

    raise ArgumentError, "Set SABAI_PRODUCTION_DATASET_APPLY=sabai:#{dataset} to confirm this production write."
  end

  private_class_method :verify_production_confirmation!
end
