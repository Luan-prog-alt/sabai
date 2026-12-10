require_relative "boot"

require "rails/all"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module Sabai
  class Application < Rails::Application
    config.generators do |generate|
      generate.assets false
      generate.helper false
      generate.test_framework :test_unit, fixture: false
    end
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Busca no mapa o ponto do bairro de imóveis e cleaners (Area.locate). Desligada nos testes.
    config.x.locate_areas = true

    # Relógio de quem usa o app, para as regras de data e horário (ScheduleClock). UTC nos testes.
    config.x.schedule_time_zone = "Brasilia"
    # Até quando dá para agendar uma limpeza ou publicar uma vaga.
    config.x.schedule_max_advance = 12.months

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks])

    # Rota cujo controller ainda não existe (áreas do admin a caminho) responde 404, não 500.
    config.action_dispatch.rescue_responses["ActionDispatch::MissingController"] = :not_found

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # config.time_zone = "Central Time (US & Canada)"
    # config.eager_load_paths << Rails.root.join("extras")
  end
end
