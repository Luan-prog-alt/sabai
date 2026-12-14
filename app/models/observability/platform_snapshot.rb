module Observability
  # Retrato da plataforma para o painel de QA: back, servidor, front e GitHub. Tudo lido deste processo
  # e deste banco, sem rede e sem token. De variável de ambiente só entram a versão e o commit do deploy.
  class PlatformSnapshot
    BOOTED_AT = Time.current
    REPOSITORY = "https://github.com/Luan-prog-alt/sabai".freeze
    KANBAN = "https://github.com/users/Luan-prog-alt/projects/1".freeze
    MISSING = "not available".freeze
    HEARTBEAT = 5.minutes

    def back
      [["Rails", Rails.version], ["Ruby", RUBY_VERSION], ["Environment", Rails.env],
       ["Schema version", read { ActiveRecord::Base.connection_pool.migration_context.current_version }],
       ["Database size", read { ApplicationController.helpers.number_to_human_size(database_bytes) }],
       ["Database connections", read { pool_use }]]
    end

    def server
      [["Release", ENV["HEROKU_RELEASE_VERSION"].presence || MISSING], ["Commit", commit || MISSING],
       ["This web process started", BOOTED_AT], ["Web threads", read { puma_threads }],
       ["Job workers alive", read { SolidQueue::Process.where(last_heartbeat_at: HEARTBEAT.ago..).count }],
       ["Last metrics saved", read { MetricRollup.maximum(:bucket_at) }],
       ["Metrics dropped by this process since it started", Collector.dropped]]
    end

    def front
      [["Stimulus controllers", read { Rails.root.glob("app/javascript/controllers/*_controller.js").size }],
       ["JavaScript packages pinned", read { Rails.application.importmap.packages.size }],
       ["turbo-rails", read { Gem.loaded_specs["turbo-rails"].version.to_s }],
       ["Browser errors", "not measured"]]
    end

    def github
      links = { "Repository" => REPOSITORY, "Pull requests" => "#{REPOSITORY}/pulls",
                "CI runs" => "#{REPOSITORY}/actions", "Kanban" => KANBAN }
      commit ? links.merge("Deployed commit #{commit.first(7)}" => "#{REPOSITORY}/commit/#{commit}") : links
    end

    private

    # O commit do deploy, quando o Heroku informa. Só aceita o formato de um SHA.
    def commit
      ENV.values_at("HEROKU_BUILD_COMMIT", "HEROKU_SLUG_COMMIT").compact.find { |sha| sha.match?(/\A\h{7,40}\z/) }
    end

    def database_bytes
      ActiveRecord::Base.connection.select_value("SELECT pg_database_size(current_database())").to_i
    end

    def pool_use
      stat = ActiveRecord::Base.connection_pool.stat
      "#{stat[:busy]} busy of #{stat[:size]}"
    end

    def puma_threads
      stats = Puma.stats_hash
      return "#{stats[:workers]} workers" if stats[:workers]

      "#{stats[:running]} running, #{stats[:backlog]} waiting" if stats[:running]
    end

    def read
      value = yield
      value.nil? ? MISSING : value
    rescue StandardError, NotImplementedError
      MISSING
    end
  end
end
