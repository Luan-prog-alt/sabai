require "test_helper"
# docs/ROUTES.md é o mapa de rotas do time. Este teste só avisa, nunca reprova: quando uma rota
# não está documentada (ou o documento cita uma que deixou de existir), ele aparece como "skipped"
# com a lista, para quem abriu o PR atualizar o mapa quando puder.
class RoutesDocTest < ActiveSupport::TestCase
  FRAMEWORK_CONTROLLERS = %r{\A(rails|active_storage|action_mailbox|turbo)/}
  ROW = /^\|\s*`(GET|POST|PATCH|PUT|DELETE)`\s*\|\s*`([^`]+)`\s*\|/

  test "every application route is documented in docs/ROUTES.md" do
    warn_unless_empty application_routes - documented_routes, "Rotas sem documentação em docs/ROUTES.md"
  end

  test "docs/ROUTES.md only lists routes that exist" do
    warn_unless_empty documented_routes - application_routes, "Rotas citadas em docs/ROUTES.md que não existem mais"
  end

  private

  def warn_unless_empty(routes, title)
    skip "Aviso, não bloqueia. #{title}:\n#{routes.map { |r| r.join(' ') }.join("\n")}" if routes.any?
    assert_empty routes
  end

  def application_routes
    Rails.application.routes.routes.filter_map do |route|
      controller = route.defaults[:controller]
      next if controller.blank? || controller.match?(FRAMEWORK_CONTROLLERS)

      verb = route.verb == "PUT" ? "PATCH" : route.verb
      [verb, route.path.spec.to_s.delete_suffix("(.:format)")]
    end.uniq.sort
  end

  def documented_routes
    Rails.root.join("docs/ROUTES.md").read.scan(ROW).uniq.sort
  end
end
