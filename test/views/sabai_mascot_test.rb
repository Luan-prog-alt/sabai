require "test_helper"

class SabaiMascotTest < ActiveSupport::TestCase
  STATES = %w[idle hover listening thinking searching success confused worried surprised relieved].freeze

  test "each approved expression renders as a labeled or decorative SVG without JavaScript" do
    idle = mascot
    faces = JSON.parse(idle["data-sabai-mascot-faces-value"])

    assert_equal STATES.sort, faces.keys.sort
    assert_equal "480 175 620 690", idle["viewbox"]
    assert_equal "true", idle["aria-hidden"]
    assert_equal "false", idle["focusable"]
    assert_equal "idle", mascot(state: :unknown)["data-sabai-mascot-state"]

    STATES.each do |state|
      svg = mascot(state: state, label: "Sabai mascot")
      lid, iris, shine = expression(svg)
      face = faces.fetch(state)

      assert_equal state, svg["data-sabai-mascot-state"]
      assert_equal "img", svg["role"]
      assert_equal "Sabai mascot", svg["aria-label"]
      assert_equal face.fetch("lid"), lid["d"]
      assert_equal face.fetch("iris", faces.fetch("idle").fetch("iris")), iris["d"]
      assert_equal face.key?("iris") ? "1" : "0", iris["opacity"]
      assert_equal iris["opacity"], shine["opacity"]
      x, y = face.fetch("shine")
      assert_equal "transform: translate(#{x}px, #{y}px)", shine["style"]
    end

    success_lid, = expression(mascot(state: :success))
    assert_equal "M694 630 C735 551 823 551 875 630", success_lid["d"]
    assert_equal "17", success_lid["stroke-width"]
  end

  test "both palettes work together without SVG ids or external references" do
    document = Nokogiri::HTML.fragment(render_mascot + render_mascot(variant: :inverse, state: :success, size: 32))
    green, white = document.css("svg")

    assert_equal 2, document.css("[data-controller='sabai-mascot']").size
    assert_empty document.css("svg [id], svg[id], svg use")
    assert_equal "#064e3b", green.at_css("g > path")["fill"]
    assert_equal "#fff", expression(green).last["fill"]
    assert_equal "#fff", white.at_css("g > path")["fill"]
    assert_equal "#064e3b", expression(white).last["fill"]
    assert_equal "32", white["width"]
    assert_equal "idle", green["data-sabai-mascot-state"]
    assert_equal "success", white["data-sabai-mascot-state"]
  end

  test "the SVG favicon retains the resting paths with the approved inverse palette" do
    favicon = Nokogiri::XML(Rails.root.join("public/icon.svg").read, &:strict)
    favicon.remove_namespaces!

    assert_equal "#064E3B", favicon.at_css("rect")["fill"]
    assert_equal "#fff", favicon.at_css("path")["fill"]
    resting_paths = mascot.css("path").first(7).map { |path| path["d"] }
    favicon_paths = favicon.css("path").map { |path| path["d"] }
    assert_equal resting_paths, favicon_paths
    assert_empty favicon.css("script, animate, [id]")
  end

  test "public favicon raster files have the intended formats and dimensions" do
    { "icon-32.png" => 32, "apple-touch-icon.png" => 180, "icon.png" => 512 }.each do |filename, size|
      png = Rails.root.join("public", filename).binread
      assert_equal "\x89PNG\r\n\x1A\n".b, png.byteslice(0, 8)
      assert_equal "IHDR", png.byteslice(12, 4)
      assert_equal [size, size], png.byteslice(16, 8).unpack("N2")
    end

    ico = Rails.root.join("public/favicon.ico").binread
    assert_equal [0, 1, 2], ico.byteslice(0, 6).unpack("v3")
    assert_equal [16, 16], ico.byteslice(6, 2).bytes
    assert_equal [32, 32], ico.byteslice(22, 2).bytes
  end

  private

  def render_mascot(**locals)
    ApplicationController.render(partial: "shared/sabai_mascot", locals: locals)
  end

  def mascot(**locals)
    Nokogiri::HTML.fragment(render_mascot(**locals)).at_css("svg")
  end

  def expression(svg)
    %w[lid iris shine].map { |part| svg.at_css("[data-sabai-mascot-target='#{part}']") }
  end
end
