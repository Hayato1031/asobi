# frozen_string_literal: true

require "test_helper"
require "json"
require "tmpdir"
require "fileutils"
require "timeout"
require_relative "web/canvas-fuzz"

# The browser painter (lib/asobi/web/paint.js) in plain Node, on fake
# canvases (test/web/paint-check.js): every kind of node and effect draws
# without an error, lengths in a look follow the transform, and every shape
# is filled on its own. Skipped without node. rake pixels compares its
# pixels with SVG's in Chrome.
class PaintTest < Minitest::Test
  include AsobiTestHelper

  PAINT = File.expand_path("../lib/asobi/web/paint.js", __dir__)
  CHECK = File.expand_path("../lib/asobi/web/check.js", __dir__)

  def node
    found = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
    found || skip("node is not installed")
  end

  def reel(picture, **options) = Asobi::Reel.of(picture, renderer: :canvas, **options)

  # A reel asobi made, with this scene and these tables instead.
  def handmade(scene, **tables) = reel(circle(1).colored(:crimson)).merge("scene" => scene, **tables.transform_keys(&:to_s))

  # Draws each case ({ name => [reel, options] }) at 400 x 300 pixels; with
  # check, each reel goes through check.js first, as the player's do.
  def paint(cases, check: false)
    Dir.mktmpdir("asobi-paint") do |dir|
      file = File.join(dir, "cases.json")
      list = cases.map { |name, (r, options)| { name:, reel: r, width: 400, height: 300, options: options || {}, check: } }
      File.write(file, JSON.generate(list, max_nesting: false))
      out, err, status = capture3_utf8(node, File.expand_path("web/paint-check.js", __dir__), PAINT, file, CHECK)
      assert status.success?, err
      JSON.parse(out)
    end
  end

  # The first node of +kind+ in a reel's scene.
  def find(node, kind)
    return node if node[0] == kind

    node.each { |child| (found = child.is_a?(Array) && find(child, kind)) and return found }
    nil
  end

  def test_every_kind_of_node_and_effect_draws
    pictures = {
      shapes: [circle(8), ellipse(12, 7), rect(16, 10), triangle(14), ring(12, 4), text("hi", font: "serif")].to_art,
      lines: [line(30).outlined(:navy, width: 3), circle(10).colored(:gold).stroke(:navy, width: 3).rotate(20)].to_art,
      fade: [circle(10).colored(:crimson).opacity(0.5), [circle(4), circle(4).move(right: 3)].to_art.opacity(0.5)].to_art,
      gradients: [circle(12).colored(from: :gold, to: :crimson), circle(8).colored(from: :white, to: :navy, around: true),
                  circle(4).repeat(4).in_row(gap: 2).colored(from: :deeppink, to: :teal)].to_art,
      effects: [circle(6).glowing(4), circle(6).glowing(6, color: :gold).blurred(1), square(10).shadowed(3, color: :navy),
                circle(3).repeat(9).in_grid(3, gap: 1).clipped_by(heart(20)).blended(:screen),
                [circle(5), square(6)].to_art.colored(from: :orange, to: :purple).opacity(0.7).glowing(3).shadowed(2)].to_art,
      windows: [circle(3).repeat(9).in_grid(3, gap: 1).clipped_by([circle(6), square(6).move(right: 6)].to_art),
                star(5, 12).glowing(5).clipped_by(circle(10)), text("Ruby", size: 20).clipped_by(circle(8))].to_art,
      kaleidoscope: star(5, 8).colored(:crimson).move(right: 10).kaleidoscope(6).move(right: 12).kaleidoscope(4)
    }
    cases = pictures.to_h { |name, picture| [name.to_s, [reel(picture)]] }
    cases["grain"] = [reel(circle(20).colored(:crimson), grain: true), { grain: true }]
    cases["unfiltered"] = [reel(pictures[:effects]), { filter: false }]
    cases["empty"] = [reel(circle(0))]
    got = paint(cases)

    got.each do |name, result|
      assert_nil result["error"], name
      assert_equal 0, result["newCanvases"], "#{name}: a second draw takes its layers from the pool"
    end
    assert_equal %w[hi], got["shapes"]["texts"]
    assert_operator got["effects"]["filters"].size, :>=, 2, "uncoloured glow and blur through ctx.filter"
    refute_empty got["effects"]["shadows"], "a shadow and a coloured glow as canvas shadows"
    assert_includes got["effects"]["ops"], "screen"
    assert_operator got["windows"]["clips"], :>=, 1, "a window of one shape cuts with its outline"
    assert_includes got["windows"]["ops"], "source-in", "a window of more shapes covers"
    assert_includes got["kaleidoscope"]["ops"], "lighter"
    assert_equal "pattern", got["grain"]["styles"].last, "the grain: its tile over the whole canvas"
    assert_equal 2, got["grain"]["count"]["fillRect"], "the background and the grain"
    assert_empty got["unfiltered"]["filters"], "without ctx.filter"
    assert_operator got["unfiltered"]["pixels"], :>=, 1, "an uncoloured blur blurs the pixels instead"
    assert_equal 0, got["empty"]["layers"]
  end

  # The deviation of the first effect in a reel, and what the painter blurs by
  # in canvas pixels (from ctx.filter, or from shadowBlur, twice it).
  def blur_of(r, result)
    sd = find(r["scene"], "look")[1]["effects"].first[1]
    drawn = result["filters"].empty? ? result["shadows"].first[2] / 2 : result["filters"].first[/\A blur\(([\d.e-]+)px\)\z/x, 1].to_f
    [sd, drawn]
  end

  def test_a_blur_grows_with_the_transform
    glow = circle(5).glowing(2)
    reels = { "glow" => reel(glow), "scaled" => reel(glow.scale(3)), "turned" => reel(square(6).blurred(1.5).scale(2).rotate(30)),
              "coloured" => reel(circle(5).glowing(2, color: :gold).scale(3)) }
    got = paint(reels.transform_values { [_1] })
    { "glow" => 1, "scaled" => 3, "turned" => 2, "coloured" => 3 }.each do |name, scale|
      sd, drawn = blur_of(reels[name], got[name])
      a, b, c, d = find(reels[name]["scene"], "place")&.dig(1) || [1, 0, 0, 1]
      assert_in_delta scale, Math.sqrt((a * d - b * c).abs), 1e-3
      assert_in_delta sd * Math.sqrt((a * d - b * c).abs) * got[name]["fit"][0], drawn, 1e-9, name
    end
    assert_equal 1, got["glow"]["filters"].uniq.size
  end

  def test_a_shadow_turns_and_grows_with_the_transform
    picture = square(10).colored(:white).shadowed(2, right: 3, blur: 1, color: :navy)
    turned = picture.rotate(120).scale(1.5)
    r = reel(turned)
    got = paint({ "plain" => [reel(picture)], "turned" => [r] })
    k = got["plain"]["fit"][0]
    assert_in_delta 3 * k, got["plain"]["shadows"].first[0], 1e-9
    assert_in_delta 2 * k, got["plain"]["shadows"].first[1], 1e-9

    a, b, c, d = find(r["scene"], "place")[1]
    _, dx, dy, sd = find(r["scene"], "look")[1]["effects"].first
    k = got["turned"]["fit"][0]
    x, y, blur = got["turned"]["shadows"].first
    assert_in_delta k * (a * dx + c * dy), x, 1e-9
    assert_in_delta k * (b * dx + d * dy), y, 1e-9
    assert_in_delta 2 * sd * k * Math.sqrt((a * d - b * c).abs), blur, 1e-9
  end

  def test_every_shape_is_filled_on_its_own
    got = paint({ "one" => [reel(circle(1).repeat(100).in_grid(10, gap: 1).colored(:crimson))],
                  "five" => [reel(circle(1).repeat(100).in_grid(10, gap: 1).colored(:crimson, :orange, :gold, :teal, :navy))],
                  "squares" => [reel(square(4).repeat(100).in_grid(10).colored(:navy, :gold))] })
    assert_equal 100, got["one"]["count"]["arc"]
    assert_equal 100, got["one"]["count"]["fill"]
    assert_equal 1, got["one"]["count"]["=fillStyle"] - 1, "one colour is set once (after the background)"
    assert_equal 100, got["five"]["count"]["fill"]
    assert_equal 101, got["squares"]["count"]["fillRect"], "the background, then each square"
    assert_equal 1, got["one"]["count"]["setTransform"], "circles only moved need no transform of their own"
  end

  # The background covers the reel's view, as svg.rb's rect does, and nothing
  # past it: a see-through one shows once where the page lays it under the
  # canvas. Drawn with a wider view (the side view's), the picture fits that
  # view and asks the same of the canvas as one prepared with it.
  def test_the_background_covers_the_view_and_no_more
    r = reel([circle(10).colored(:crimson).glowing(3), square(8).shadowed(2).move(right: 30)].to_art, paper: [100, 50], on: "#ff000080")
    wide = [-100, -75, 200, 150]
    got = paint({ "paper" => [r], "wide" => [r, { view: wide }], "prepared wide" => [r.merge("view" => wide)] })
    got.each { |name, result| assert_nil result["error"], name }
    assert_equal [-50, -25, 100, 50], r["view"]
    assert_equal [0, 50, 400, 200], got["paper"]["background"], "the view, fitted to 400 x 300"
    assert_equal [100, 100, 200, 100], got["wide"]["background"], "the reel's view, where the wider view puts it"
    assert_equal [0, 0, 400, 300], got["prepared wide"]["background"]
    %w[count filters shadows styles].each { assert_equal got["prepared wide"][_1], got["wide"][_1], _1 }
  end

  def test_words_and_font_names_stay_in_their_place
    words = "a\"b</script>"
    r = handmade(["group", [["draw", 0, 0], ["draw", 1, 0], ["draw", 2, 0]]],
                 shapes: [["text", words, 12, 0, "center", 0, 0], ["text", "x", 10, 1, "top_left", 0, 0], ["text", "y", 10, 1, "bottom_right", 0, 0]],
                 fonts: [["Menlo", "monospace"], ["Hiragino Sans", "serif"]], looks: [{ "fill" => 0 }])
    got = paint({ "words" => [r] }, check: true)["words"]
    assert_nil got["error"]
    assert_equal [words, "x", "y"], got["texts"], "the reel's strings go only into fillText"
    assert_equal ['"Menlo", monospace', '"Hiragino Sans", serif'], got["fonts"].map { _1.sub(/\A[\d.e+]+px /, "") }.uniq
    assert_includes got["fonts"], '12px "Menlo", monospace'
  end

  # Reels check.js lets through that are made to cost much or to break the
  # numbers: each draws within the canvas's bounds, or draws nothing.
  def test_strange_reels_stay_within_the_canvas
    huge = 1e9
    deep = ["draw", 1, 0]
    300.times { deep = ["look", { "alpha" => 0.5 }, deep] }
    wide = ["rect", -huge, -huge, 2 * huge, 2 * huge]
    cases = {
      "flat view" => handmade(["draw", 0, 0], view: [0, 0, 0, 40]),
      "flat place" => handmade(["place", [0.5, 0.5, 1, 1, 0, 0], ["look", { "effects" => [["glow", 2]], "region" => [-5, -5, 10, 10] }, ["draw", 0, 0]]]),
      "huge" => handmade(["look", { "effects" => [["blur", huge], ["shadow", 1e12, -1e12, huge, 0], ["glow", huge, 0]], "region" => wide.drop(1) },
                          ["group", [["draw", 0, 0], ["draw", 1, 0]]]],
                         shapes: [["text", "big", 1e6, 0, "center", 0, 0], wide], fonts: [["serif"]]),
      "deep" => handmade(deep, shapes: [["circle", 1], wide])
    }
    got = paint(cases.transform_values { [_1] }.merge("huge unfiltered" => [cases["huge"], { filter: false }],
                                                      "flat view, drawn wider" => [cases["flat view"], { view: [-10, -10, 20, 20] }]), check: true)
    got.each { |name, result| assert_nil result["error"], name }

    assert_equal({}, got["flat view"]["count"].slice("fillRect", "arc", "fill"), "an empty view: nothing, as in SVG")
    assert_equal({}, got["flat view, drawn wider"]["count"].slice("fillRect", "arc", "fill"), "nor in a wider view (the side view)")
    assert_equal({ "fillRect" => 1 }, got["flat place"]["count"].slice("fillRect", "arc", "fill"), "a flat place draws nothing")

    diagonal = Math.hypot(400, 300)
    assert_operator got["huge"]["biggest"][0], :<=, 400 + 2 * 100, "the canvas, and a quarter of its longer side either way"
    assert_operator got["huge"]["biggest"][1], :<=, 300 + 2 * 100
    refute_empty got["huge"]["filters"]
    got["huge"]["filters"].each { |filter| assert_operator filter[/[\d.]+/].to_f, :<=, diagonal }
    assert_equal 2, got["huge"]["shadows"].size
    got["huge"]["shadows"].each do |x, y, blur|
      assert_operator x.abs, :<=, diagonal
      assert_operator y.abs, :<=, diagonal
      assert_operator blur, :<=, 2 * diagonal
    end

    unfiltered = got["huge unfiltered"]
    assert_empty unfiltered["filters"]
    assert_operator unfiltered["pixels"], :>=, 1, "blurred on its pixels"
    assert_operator unfiltered["biggest"][0], :<=, 400 + 2 * 100
    assert_operator unfiltered["biggest"][1], :<=, 300 + 2 * 100

    assert_operator got["deep"]["layers"], :<=, 16, "at most 16 canvases' pixels in layers at once"
    assert_operator got["deep"]["layers"], :>=, 8
    assert_equal [400, 300], got["deep"]["biggest"]
  end

  SAFE = File.expand_path("web/paint-safe.js", __dir__)
  MORE = %w[corpus kinds].map { File.expand_path("../tmp/canvas/#{_1}", __dir__) } # rake canvas_fixtures, when made
  EXTRA_SEED = 7
  EXTRA_COUNT = 5000

  # Every reel check.js accepts paints safely (test/web/paint-safe.js): the
  # reels broken at random that canvas_check_test.rb uses, more of them,
  # reels with sizes that overflow, and the reels asobi makes, each at 640 x 400
  # and 1 x 1, with ctx.filter and without, with grain and without: nothing
  # thrown, only finite numbers asked of the canvas, layers within the bounds.
  def test_every_reel_the_check_accepts_paints_safely
    node_path = node
    Dir.mktmpdir("asobi-safe") do |dir|
      FileUtils.mkdir_p(File.join(dir, "good"))
      FileUtils.mkdir_p(File.join(dir, "bases"))
      bases = CanvasFuzz.bases
      bases.each { |name, r| File.write(File.join(dir, "bases", "#{name}.json"), Asobi::Reel.json(r)) }
      # sizes that overflow once scaled, drawn where a shape is only moved and sized
      File.write(File.join(dir, "good", "huge-circle.json"), JSON.generate(handmade(["draw", 0, 0], shapes: [["circle", 1e308]])))
      File.write(File.join(dir, "good", "huge-rect.json"), JSON.generate(handmade(["draw", 0, 0], shapes: [["rect", -1e308, -1e308, 1.7e308, 1.7e308]])))
      cases = CanvasFuzz.cases(bases) + CanvasFuzz.cases(bases, count: EXTRA_COUNT, seed: EXTRA_SEED)
      File.write(File.join(dir, "cases.jsonl"), "#{cases.join("\n")}\n")
      out, err, status = Timeout.timeout(120) { capture3_utf8(node_path, SAFE, PAINT, CHECK, dir, *MORE.select { File.directory?(_1) }) }
      assert status.success?, err
      got = JSON.parse(out)
      assert_empty got["failures"].first(5), "reels painted unsafely"
      # The broken reels alone make 451 the check accepts (CI has no tmp/canvas);
      # rake canvas_fixtures adds the reels asobi makes.
      assert_operator got["accepted"], :>, 400, "the fuzz makes reels the check accepts"
      assert_equal got["accepted"] * 8, got["draws"]
      assert_operator got["accepted"] + got["refused"], :>=, cases.size + 2 + bases.size
    end
  end
end
