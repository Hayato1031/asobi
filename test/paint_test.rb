# frozen_string_literal: true

require "test_helper"
require "json"
require "tmpdir"
require "fileutils"
require "timeout"
require_relative "web/canvas-fuzz"
require_relative "../tools/canvas/whole"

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

  # Draws each case ({ name => [reel, options, hits] }) at 400 x 300 pixels;
  # with check, each reel goes through check.js first, as the player's do.
  # With hits ([[x, y], ...]), asks picture.hit there after drawing.
  def paint(cases, check: false)
    Dir.mktmpdir("asobi-paint") do |dir|
      file = File.join(dir, "cases.json")
      list = cases.map { |name, (r, options, hits)| { name:, reel: r, width: 400, height: 300, options: options || {}, check:, hits: } }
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

  # The screen and the recording draw a grain reel in turn, each its own picture
  # on a canvas of its own size (as the player does): each keeps its noise tile,
  # made once, not again at every frame.
  def test_the_screen_and_the_recording_keep_their_grain_tiles
    script = <<~JS
      const { Canvas, load } = require(process.argv[1]), made = [];
      const { AsobiPaint } = load(process.argv[2], null, () => { const c = Canvas(); made.push(c); return c; });
      const reel = JSON.parse(require("fs").readFileSync(0, "utf8")), screen = Canvas().getContext("2d"), film = Canvas().getContext("2d");
      const a = AsobiPaint.prepare(reel), b = AsobiPaint.prepare(reel);
      for (let i = 0; i < 3; i++) { a.draw(screen, 400, 300, { grain: true }); b.draw(film, 1080, 810, { grain: true }); }
      console.log(made.filter((c) => c.width === 256 && c.height === 256).length);
    JS
    out, err, status = capture3_utf8(node, "-e", script, File.expand_path("web/paint-check.js", __dir__), PAINT,
                                     stdin_data: JSON.generate(reel(circle(20).colored(:crimson), grain: true)))
    assert status.success?, err
    assert_equal 2, out.to_i, "a tile for the screen's size and one for the recording's"
  end

  # A canvas whose longer side is 540 px (or 270) has a cell of the noise, or two, for each pixel.
  def test_there_is_grain_at_every_size
    script = <<~JS
      const { Canvas, load } = require(process.argv[1]), tiles = [];
      const { AsobiPaint } = load(process.argv[2], null, () => { const c = Canvas(); Object.defineProperty(c.getContext("2d"), "putImageData", { value: (img) => tiles.push(img.data) }); return c; });
      const reel = JSON.parse(require("fs").readFileSync(0, "utf8"));
      for (const w of [400, 539, 540, 541, 270, 1080]) AsobiPaint.prepare(reel).draw(Canvas().getContext("2d"), w, w, { grain: true });
      console.log(JSON.stringify(tiles.map((data) => { let sum = 0; for (let i = 3; i < data.length; i += 4) sum += data[i]; return sum / 65536; })));
    JS
    out, err, status = capture3_utf8(node, "-e", script, File.expand_path("web/paint-check.js", __dir__), PAINT,
                                     stdin_data: JSON.generate(reel(circle(20).colored(:crimson), grain: true)))
    assert status.success?, err
    strengths = JSON.parse(out)
    assert_equal 6, strengths.size
    strengths.each { assert_in_delta strengths[0], _1, strengths[0] * 0.25, strengths.inspect }
  end

  # A value turns the frames of a block as it does a word: each copy of a trail, and each picture of a
  # row that goes one by one, is as far behind as its delay. Where the circles are (view units), at 0.5 and 0.75.
  def test_frames_a_value_turns_are_as_late_as_their_delay
    script = <<~JS
      const { Recorder, load } = require(process.argv[1]), { AsobiPaint, AsobiCheck } = load(process.argv[2], process.argv[3], () => Recorder());
      console.log(JSON.stringify(JSON.parse(require("fs").readFileSync(0, "utf8")).map((reel) => [0.5, 0.75].map((v) => {
        const c = Recorder(400, 400);
        AsobiPaint.prepare(AsobiCheck.reel(reel)).draw(c.getContext("2d"), 400, 400, { drive: [v], view: [-200, -200, 400, 400] });
        return c.shapes.filter((s) => s.path === "arc").map((s) => Math.round(s.m[4] - 200)).sort((a, b) => a - b);
      }))));
    JS
    slide = ->(picture) { picture.animate(1) { |c, t| c.move(right: 100 * t) } }
    reels = [slide[circle(5)].trail(2, gap: 0.25), slide[circle(5).repeat(3).in_column].one_by_one(gap: 0.25), slide[circle(5)]].map { reel(_1.by(:slider, :a)) }
    out, err, status = capture3_utf8(node, "-e", script, File.expand_path("web/paint-check.js", __dir__), PAINT, CHECK, stdin_data: JSON.generate(reels))
    assert status.success?, err
    assert_equal [[[0, 25, 50], [25, 50, 75]], [[0, 25, 50], [25, 50, 75]], [[50], [75]]], JSON.parse(out)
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

  # The weight goes before the size and the spacing is the canvas's, in what
  # is drawn and in what is measured (at 999 pixels when it moves: as many
  # times the spacing). A canvas keeps its spacing when it gets a new font, so
  # the words drawn next say theirs, wherever they are; a page of words with
  # none says it once.
  def test_words_have_their_own_weight_and_spacing
    plain = text("plain", size: 20)
    apart = text("apart", size: 20, spacing: 3)
    bold = text("bold", size: 20, weight: :bold)
    both = text("both", size: 20, weight: 250, spacing: -1.5)
    all = [plain, apart, plain, bold, both, plain].each_with_index.map { |t, i| t.move(down: 25 * i - 60) }.to_art
    cases = { "still" => all, "moving" => all.drift(right: 9, down: 5), "each in a layer" => all.change_each { _1.glowing(2) },
              "in one layer" => all.glowing(2).blurred(1), "one by one" => all.pulse.one_by_one, "turned" => all.change_each { _1.rotate(20) },
              "lined" => all.colored(:gold).stroke(:navy, width: 1), "clicked" => all.spin.when_clicked,
              "a page of plain ones" => Array.new(60) { |i| plain.move(right: i % 6 * 60 - 160, down: i / 6 * 25 - 120) }.to_art }
    script = <<~JS
      const { Canvas, load, record } = require(process.argv[1]), reels = JSON.parse(require("fs").readFileSync(0, "utf8")), out = {};
      let sets = 0, sizes = new Set();
      const make = () => { const c = Canvas(), x = c.getContext("2d"), measure = x.measureText;
        const mine = new Proxy(x, { get: (t, k) => k !== "measureText" ? t[k] : (s) => { sizes.add(`${s} ${t.font} ${t.letterSpacing}`); return measure(s); },
          set: (t, k, v) => { if (k === "letterSpacing") sets++; t[k] = v; return true; } });
        c.getContext = () => mine; return c; };
      const page = load(process.argv[2], process.argv[3], make);
      for (const name in reels) {
        const p = page.AsobiPaint.prepare(page.AsobiCheck.reel(reels[name])), main = make(), seen = new Set();
        sizes = new Set();
        for (let i = 0; i < 4; i++) {
          sets = 0;
          for (const [, call, args, , f] of record(() => p.draw(main.getContext("2d"), 400, 300, { t: i / 10, drive: p.reacts.map(() => i / 10) }))) if (/Text$/.test(call)) seen.add(`${args[0]} ${f.font} ${f.letterSpacing}`);
        }
        out[name] = { seen: [...seen].sort(), sets, measured: [...sizes] };
      }
      console.log(JSON.stringify(out));
    JS
    out, err, status = capture3_utf8(node, "-e", script, File.expand_path("web/paint-check.js", __dir__), PAINT, CHECK,
                                     stdin_data: JSON.generate(cases.transform_values { reel(_1, paper: [400, 300]) }))
    assert status.success?, err
    got = JSON.parse(out)
    said = ["apart 400 20px sans-serif 3px", "bold 700 20px sans-serif 0px", "both 250 20px sans-serif -1.5px", "plain 20px sans-serif 0px"]
    page = got.delete("a page of plain ones")
    got.each do |name, result|
      assert_equal said, result["seen"], name
      result["measured"].each do |line|
        string, font, spacing = line.match(/\A(\w+) (.*) (\S+)px\z/).captures
        size = font[/\S+(?=px)/].to_f
        assert_equal({ "apart" => "400 ", "bold" => "700 ", "both" => "250 ", "plain" => "" }[string], font[/\A(\d+ )?(?=\S+px)/], "#{name}: #{line}")
        assert_in_delta({ "apart" => 3, "both" => -1.5 }.fetch(string, 0) * size / 20, spacing.to_f, 1e-9, "#{name}: #{line}")
      end
      assert_operator result["measured"].size, :>=, 4, name
    end
    assert(got["moving"]["measured"].any? { _1.start_with?("both 250 999px sans-serif -74.9") })
    assert_equal ["plain 20px sans-serif 0px"], page["seen"]
    assert_equal 1, page["sets"]
  end

  # Reels check.js lets through that are made to cost much or to break the
  # numbers: each draws within the canvas's bounds, or draws nothing.
  def test_strange_reels_stay_within_the_canvas
    huge = 1e9
    deep = ["group", [["draw", 1, 0], ["draw", 0, 0]]] # (one shape alone would need no layer)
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

  # --- stage 2: the clock, reacts and hits (reels by hand, each part where
  # a test looks, each through check.js; the canvas's pixels their units).
  # The moving reels Ruby builds are drawn in the last test and clock_test.rb.

  COLORS = [[220, 20, 60, 1], [0, 0, 128, 1], [0, 0, 0, 0], [255, 215, 0, 1]].freeze
  LOOKS = [{ "fill" => 0 }, { "stroke" => 1, "width" => 4 }, { "fill" => 2 }, { "fill" => 3 }, { "fill_shift" => true }].freeze
  SHAPES = [["circle", 20], ["rect", -10, -10, 20, 20], ["text", "hello", 20, 0, "center", 0, 0], ["ellipse", 20, 10]].freeze

  def moving(scene, **tables)
    handmade(scene, view: [0, 0, 400, 300], colors: COLORS, looks: LOOKS, shapes: SHAPES, fonts: [["sans-serif"]], **tables)
  end

  def click(node) = ["react", { "turn" => "click" }, node]
  def at(x, y, node) = ["move", x, y, node]

  # Hits: in a fill, on a line, in a see-through fill and in a shape at alpha
  # 0, not in a glow nor out of a window; words by their box (the fake
  # canvas measures a letter half its size wide, 0.9 of it up, 0.25 down).
  def test_a_hit_is_in_a_fill_or_on_a_line_whatever_its_alpha
    scene = ["group", [click(at(100, 100, ["draw", 0, 0])),
                       ["react", { "turn" => "hover" }, at(200, 100, ["draw", 0, 1])],
                       click(at(300, 100, ["draw", 0, 2])),
                       click(at(100, 200, ["word", { "is" => "flash", "every" => 1, "from" => 0, "to" => 1 }, ["draw", 3, 0], [-20, -10, 40, 20]])),
                       click(at(200, 200, ["look", { "effects" => [["glow", 6, 3]], "region" => [-40, -40, 80, 80] }, ["draw", 0, 0]])),
                       click(at(300, 200, ["look", { "effects" => [["clip", ["draw", 1, 0]]], "region" => [-12, -12, 24, 24] }, ["draw", 0, 0]])),
                       click(at(300, 270, ["draw", 2, 0]))]]
    points = { [100, 100] => [0], [119, 100] => [0], [121, 100] => [], [200, 100] => [], [221.5, 100] => [1], [222.5, 100] => [],
               [300, 100] => [2], [100, 200] => [3], [118, 200] => [3], [200, 200] => [4], [222, 200] => [],
               [305, 205] => [5], [300, 215] => [], [276, 270] => [6], [324, 260] => [6], [274, 270] => [], [300, 260] => [6],
               [300, 283] => [], [300, 256] => [] }
    got = paint({ "hits" => [moving(scene), {}, points.keys] }, check: true)["hits"]
    assert_nil got["error"]
    assert_equal points.values, got["hits"], points.keys.zip(got["hits"]).inspect
    assert_equal %w[click hover click click click click click], got["reacts"].map { _1["turn"] }
    assert_equal 1, got["reacts"][3]["length"], "a react's length: the longest every of its parts"
    refute got["moving"], "parts that move only when a react drives them"
  end

  # Words with a spacing are hit from their first letter to their last: the
  # room after that is no part of them, and put far back they go the other way.
  def test_a_hit_on_words_with_a_spacing
    # letters 10 wide: 40 apart, then 20 back
    shapes = [["text", "ww", 20, 0, "center", 15, 0, 400, 30], ["text", "ww", 20, 0, "center", -15, 0, 400, -30], ["text", "ww", 20, 0, "left", 0, 0, 700, 0]]
    scene = ["group", [click(at(100, 100, ["draw", 0, 0])), click(at(200, 100, ["draw", 1, 0])), click(at(300, 100, ["draw", 2, 0]))]]
    points = { [74, 100] => [], [76, 100] => [0], [124, 100] => [0], [126, 100] => [], [154, 100] => [], [100, 119] => [],
               [184, 100] => [], [186, 100] => [1], [214, 100] => [1], [216, 100] => [] }
    got = paint({ "hits" => [moving(scene, shapes:), {}, points.keys] }, check: true)["hits"]
    assert_nil got["error"]
    assert_equal points.values, got["hits"], points.keys.zip(got["hits"]).inspect
  end

  # A window shows what it draws, as in SVG: a line at its width, a see-through
  # colour by its share. Only a shape filled in full cuts with its outline.
  # What shows can be hit: not what is inside a ring.
  def test_a_window_shows_what_it_draws
    paper = square(40).colored(:crimson)
    windows = { "full" => circle(15), "line" => line(30).stroke(:navy, width: 6), "ring" => circle(15).outlined(:navy, width: 6),
                "half" => circle(15).opacity(0.5), "lined" => circle(12).colored(:gold).stroke(:navy, width: 6), "fading" => circle(15).colored(from: :black, to: "#00000000") }
    # At 400 x 300 on a paper of 40 x 30: 10 pixels a unit, the middle at 200, 150.
    points = { "middle" => [200, 150], "edge" => [340, 150], "above" => [200, 90], "outside" => [380, 20] }
    shows = { "full" => %w[middle edge above], "line" => %w[middle edge], "ring" => %w[edge], "half" => %w[middle edge above],
              "lined" => %w[middle edge above], "fading" => %w[middle edge above] }
    got = paint(windows.to_h { |name, window| [name, [reel(paper.clipped_by(window).pulse(1).when_clicked, paper: [40, 30]), {}, points.values]] }, check: true)
    got.each do |name, result|
      assert_nil result["error"], name
      assert_equal name != "full", result["ops"].include?("source-in"), "#{name}: cut with the outline only when that is all it draws"
      assert_equal shows[name], points.keys.zip(result["hits"]).filter_map { |point, hit| point unless hit.empty? }, name
    end
  end

  # Chrome puts the baseline of level words on a whole pixel, so words that
  # move would hop against the shapes that move with them. They are drawn on a
  # whole pixel of a layer, and it goes the rest of the way; past 8, they lean
  # by less than shows. Their middle is not rounded at each size. Words that
  # stay are drawn as ever, as SVG has them.
  def test_words_that_move_do_not_stand_on_whole_pixels
    word = text("a", size: 10)
    # Some 7 pixels a unit: the fake font's lines are 63.2 (63) pixels up and 17.5 (18) down, 22.5 to the middle.
    still = 22.5 / (400 / 57.0)
    got = paint({ "still" => [reel(word, paper: [57, 42])], "fading" => [reel(word.fade, paper: [57, 42]), { t: 0.3 }],
                  "drift" => [reel(word.drift(down: 3), paper: [57, 42]), { t: 0.3 }], "pulse" => [reel(word.pulse(2), paper: [57, 42]), { t: 0.3 }],
                  "at rest" => [reel(word.pulse(2).when_clicked, paper: [57, 42])], "animate" => [reel(word.animate(2) { |w, t| w.move(right: 9 * t) }, paper: [57, 42]), { t: 0.3 }],
                  "beside" => [reel([word, circle(2).drift(down: 3)].to_art, paper: [57, 42]), { t: 0.3 }], "turned" => [reel(word.spin, paper: [57, 42]), { t: 0.3 }],
                  "whole frames" => [WholeReel.of(reel(word.animate(2) { |w, t| w.move(right: 9 * t) }, paper: [57, 42])), { t: 0.3 }] }, check: true)
    got.each { |name, result| assert_nil result["error"], name }
    level = ->(name) { got[name]["words"].map { |_, m, _, _, layer| m[1].zero? && !layer } }
    assert_in_delta still, got["still"]["words"].dig(0, 2), 1e-9, "words that stay: the font's lines in whole pixels"
    %w[still fading beside].each { |name| assert_equal [true], level[name], "#{name}: these words stay" }
    ["drift", "pulse", "at rest", "animate", "whole frames"].each do |name|
      text, m, y, down, layer = got[name]["words"].fetch(0)
      assert_equal ["a", 0], [text, m[1]], "#{name}: level, on a layer"
      assert_in_delta (0.9 - 0.25) / 2 * 10, y, 0.01, "#{name}: the font's middle, whatever the size"
      assert_in_delta down.round, down, 1e-6, "#{name}: on a whole pixel of the layer"
      assert_operator layer[1].abs % 1, :>, 1e-3, "#{name}: the layer is not on one"
    end
    # Only up and down: a layer between two pixels blurs what is upright, and along their line Chrome puts words well.
    ["drift", "pulse", "at rest", "animate"].each { |name| assert_equal 0, got[name]["words"].dig(0, 4, 0) % 1, "#{name}: on whole pixels sideways" }
    # Where they are, layer and all: 3 / 2 (1 - cos(2 pi 0.3 / 4)) units down, from the middle of 300 pixels.
    down, layer = got["drift"]["words"].dig(0, 3), got["drift"]["words"].dig(0, 4, 1)
    assert_in_delta 150 + (3.25 + 1.5 * (1 - Math.cos(0.15 * Math::PI))) * 400 / 57, down + layer, 0.1, "drift: just where the shapes beside them go"
    assert_operator got["turned"]["words"].dig(0, 1, 1).abs, :>, 0.1, "turned words are not level: left as they are"
    assert_nil got["turned"]["words"].dig(0, 4)
  end

  # A layer for each of them takes 0.1 ms a frame: past 8 all of them lean, from the
  # second frame on (paint draws two), so none of them changes from one to the other.
  def test_many_words_that_move_lean
    crowd = ->(n) { reel((0...n).map { |i| text("a", size: 4).move(right: 5 * i - 25) }.to_art.drift(down: 3), paper: [57, 42]) }
    got = paint({ "8" => [crowd[8], { t: 0.3 }], "9" => [crowd[9], { t: 0.3 }] }, check: true)
    got.each { |name, result| assert_nil result["error"], name }
    assert_equal [[0, true]] * 8, got["8"]["words"].map { |_, m, _, _, layer| [m[1], !layer.nil?] }
    assert_equal [[0.0005, false]] * 9, got["9"]["words"].map { |_, m, _, _, layer| [m[1], !layer.nil?] }, "a lean Chrome's 1/1024 steps still see"
  end

  # Words that wait for a click among many turned ones go on the sheet of still
  # letters. It is larger than the canvas, where a layer ends: they lean there,
  # and are not counted with those that move.
  def test_waiting_words_are_whole_on_the_sheet
    turned = (0...300).map { |i| text("a", size: 2).rotate(i + 3).move(right: i % 20 - 10, down: i / 20 - 7) }
    waiting = (0...4).map { |i| text("waiting", size: 6).pulse(2).when_clicked.move(down: 5 * i - 8) }
    script = <<~JS
      const { Canvas, load, record } = require(process.argv[1]), reel = JSON.parse(require("fs").readFileSync(0, "utf8"));
      const page = load(process.argv[2], process.argv[3]), main = Canvas(), p = page.AsobiPaint.prepare(page.AsobiCheck.reel(reel)), out = [];
      for (let i = 0; i < 9; i++) {
        const calls = record(() => p.draw(main.getContext("2d"), 400, 300, { t: i / 60, drive: p.reacts.map(() => 0) }));
        const onto = (canvas) => calls.filter((c) => c[1] === "drawImage" && canvas && c[0].canvas === canvas.id).length;
        out.push([onto(main), onto(p.L && p.L.canvas)]);
      }
      console.log(JSON.stringify(out));
    JS
    out, err, status = capture3_utf8(node, "-e", script, File.expand_path("web/paint-check.js", __dir__), PAINT, CHECK, stdin_data: JSON.generate(reel((turned + waiting).reduce(:+), paper: [57, 42])))
    assert status.success?, err
    assert_equal [[4, 0], [304, 0]], JSON.parse(out).uniq, "[copies onto the canvas, onto the sheet]: four layers with words, then all from the sheet, where no layer went"
  end

  # What fades keeps its blend: one layer, put on the canvas with both. A
  # layer around it for the fade would have nothing below to blend with.
  def test_a_fading_picture_keeps_its_blend
    dot = circle(20).colored(:teal).blended(:multiply)
    ways = { "fade" => dot.fade(every: 4, to: 0.2), "moved" => dot.move(right: 5).spin(every: 4).fade(every: 4, to: 0.2),
             "blurred" => dot.blurred(2).fade(every: 4, to: 0.2), "see-through" => dot.opacity(0.5).fade(every: 4, to: 0.2),
             "group" => (dot + square(4)).fade(every: 4, to: 0.2), "a group of one" => dot.repeat(1).fade(every: 4, to: 0.2),
             # frames: one picture as itself, two as a group; the blend of the frame that shows, and of no other
             "frames" => dot.animate(4) { |c, t| c.move(right: t) }.fade(every: 4, to: 0.2),
             "frames of two" => dot.animate(4) { |c, t| c + square(4).move(right: t) }.fade(every: 4, to: 0.2),
             "frames of a group of one" => dot.animate(4) { |c, t| c.repeat(1).move(right: t) }.fade(every: 4, to: 0.2),
             "a group of frames" => dot.animate(4) { |c, t| c.move(right: t) }.repeat(1).fade(every: 4, to: 0.2),
             "blended only now" => circle(20).animate(4) { |c, t| t < 0.4 ? c : c.blended(:screen) }.fade(every: 4, to: 0.2),
             "blended only before" => circle(20).colored(:teal).animate(4) { |c, t| t < 0.4 ? c.blended(:screen).glowing(2) : c.glowing(2) }.fade(every: 4, to: 0.2) }
    script = <<~JS
      const { Canvas, load, record } = require(process.argv[1]), reels = JSON.parse(require("fs").readFileSync(0, "utf8")), out = {};
      for (const name in reels) {
        const page = load(process.argv[2], process.argv[3]), main = Canvas(), p = page.AsobiPaint.prepare(page.AsobiCheck.reel(reels[name]));
        const puts = record(() => p.draw(main.getContext("2d"), 400, 300, { t: 2, drive: [] })).filter((c) => c[0].canvas === main.id && c[1] === "drawImage")
          .map((c) => [c.at(-1).globalCompositeOperation, +c.at(-1).globalAlpha.toFixed(3)]);
        out[name] = puts;
      }
      console.log(JSON.stringify(out));
    JS
    reels = ways.transform_values { reel(_1, paper: [80, 60]) }
    out, err, status = capture3_utf8(node, "-e", script, File.expand_path("web/paint-check.js", __dir__), PAINT, CHECK, stdin_data: JSON.generate(reels))
    assert status.success?, err
    # (blurred, glowing: faded before the effect, so copied as they are)
    assert_equal({ "fade" => [["multiply", 0.2]], "moved" => [["multiply", 0.2]], "blurred" => [["multiply", 1]], "see-through" => [["multiply", 0.1]],
                   "group" => [["source-over", 0.2]], "a group of one" => [["source-over", 0.2]], "frames" => [["multiply", 0.2]],
                   "frames of two" => [["source-over", 0.2]], "frames of a group of one" => [["source-over", 0.2]],
                   "a group of frames" => [["source-over", 0.2]], "blended only now" => [["screen", 0.2]], "blended only before" => [["source-over", 1]] }, JSON.parse(out))
  end

  # The order of Asobi::Drawing, and of SVG: a picture, then how far you see
  # through it, then its glow or shadow, then its blend. What fades a group
  # fades it finished, and nothing is faded twice: each fade is in one place.
  def test_a_picture_is_faded_before_its_effects_and_a_group_after
    dot = circle(20).colored(:teal)
    halves = { "opacity" => ->(a) { a.opacity(0.2) }, "fade" => ->(a) { a.fade(every: 4, to: 0.2) }, "flash" => ->(a) { a.flash(from: 0.2, to: 0.2, every: 4) },
               "spin, opacity" => ->(a) { a.spin(every: 4).opacity(0.2) }, "frames" => ->(a) { a.animate(4) { |c, t| c.rotate(t) }.fade(every: 4, to: 0.2) } }
    kinds = { "glow" => ->(a) { a.glowing(4) }, "gold" => ->(a) { a.glowing(4, color: :gold) }, "shadow" => ->(a) { a.shadowed(6) },
              "all" => ->(a) { a.glowing(4).shadowed(3).blended(:multiply) } }
    cases = halves.flat_map do |way, see|
      kinds.flat_map do |kind, effect|
        [[[way, kind, "one"], see[effect[dot]]], [[way, kind, "group"], see[effect[dot].repeat(1)]], [[way, kind, "two"], see[effect[dot] + square(4)]]]
      end
    end.to_h
    script = <<~JS
      const { Canvas, load, record } = require(process.argv[1]), reels = JSON.parse(require("fs").readFileSync(0, "utf8")), out = {};
      for (const name in reels) {
        const page = load(process.argv[2], process.argv[3]), main = Canvas(), p = page.AsobiPaint.prepare(page.AsobiCheck.reel(reels[name]));
        const calls = record(() => p.draw(main.getContext("2d"), 400, 300, { t: 2, drive: [] })), seen = [];
        for (const [c, what, ...rest] of calls) {
          const s = rest.at(-1);
          if (what === "fillRect" && s.globalCompositeOperation === "destination-in") seen.push(["before", s.fillStyle]);
          if (what === "drawImage" && s.globalAlpha < 1) seen.push([c.canvas === main.id ? "onto the canvas" : "inside", +s.globalAlpha.toFixed(3)]);
        }
        out[name] = seen;
      }
      console.log(JSON.stringify(out));
    JS
    out, err, status = capture3_utf8(node, "-e", script, File.expand_path("web/paint-check.js", __dir__), PAINT, CHECK,
                                     stdin_data: JSON.generate(cases.to_h { |name, art| [name.join(" "), reel(art, paper: [80, 60])] }))
    assert status.success?, err
    got = JSON.parse(out)
    cases.each_key do |way, kind, what|
      expected = what == "one" ? [["before", "rgba(0,0,0,0.2)"]] : [["onto the canvas", 0.2]]
      assert_equal expected, got["#{way} #{kind} #{what}"], "#{way}, #{kind}, #{what}"
    end
    # as SVG has them: opacity inside the filter for one, around it for a group
    order = ->(art) { (svg = art.at(2).svg).index("opacity=") <=> svg.index("filter=") }
    assert_equal [1, -1, -1], %w[one group two].map { order[cases[["fade", "glow", _1]]] }
  end

  # A canvas blurs as far every way. Under a matrix that stretches one way
  # more, an effect is drawn with that undone, then stretched (two layers
  # more); an even one, turned or mirrored too, is drawn as ever.
  def test_an_effect_is_stretched_with_its_picture
    ways = { "even" => ->(a) { a.scale(2).rotate(30) }, "mirrored" => ->(a) { a.scale(width: -1, height: 1) }, "thin" => ->(a) { a.scale(width: 0.25, height: 1) },
             "edge on" => ->(a) { a.scale(width: 0.0001, height: 1) } }
    kinds = { "glow" => ->(a) { a.glowing(4) }, "gold" => ->(a) { a.glowing(4, color: :gold) }, "blur" => ->(a) { a.blurred(2) }, "shadow" => ->(a) { a.shadowed(3, blur: 4) } }
    cases = kinds.flat_map { |kind, effect| ways.flat_map { |way, turn| [true, false].map { |filter| [[kind, way, filter], [reel(turn[effect[square(20)]], paper: [80, 60]), { filter: }]] } } }.to_h
    got = paint(cases.transform_keys { _1.join(" ") })
    got.each do |name, result|
      assert_nil result["error"], name
      assert_equal 0, result["newCanvases"], "#{name}: every layer goes back to the pool"
    end
    kinds.each_key do |kind|
      assert_equal got["#{kind} even true"]["layers"], got["#{kind} mirrored true"]["layers"], kind
      assert_equal got["#{kind} even true"]["layers"] + 2, got["#{kind} thin true"]["layers"], kind
    end
  end

  # What a stretched blur costs and keeps: turning does not make its layers
  # grow (each as wide as the widest and as tall as the tallest it was), a
  # line is not squeezed out of its copy, and no canvas is longer than one can be.
  def test_a_stretched_blur_stays_in_its_room
    cases = { "turning" => rect(100, 2500).blurred(1).scale(width: 1, height: 0.04).spin(every: 4), "thin" => rect(1, 400).blurred(2).scale(width: 1, height: 0.04),
              "long" => rect(180, 1000).blurred(3).scale(width: 1, height: 0.08).spin(every: 4) }.transform_values { reel(_1, paper: [100, 100]) }
    script = <<~JS
      const { Recorder, load } = require(process.argv[1]), reels = JSON.parse(require("fs").readFileSync(0, "utf8")), out = {};
      for (const name in reels) {
        const made = [], copies = [], side = name === "long" ? 1900 : 256, make = () => { const c = Recorder(), x = c.getContext("2d"), put = x.drawImage; made.push(c);
          x.drawImage = (...a) => { const m = x.matrix(), least = Math.min(Math.hypot(m[0], m[1]), Math.hypot(m[2], m[3])); if (Math.abs(least - 1) > 1e-6) copies.push(least); put(...a); }; return c; };
        const page = load(process.argv[2], process.argv[3], make), main = Recorder(side, side), p = page.AsobiPaint.prepare(page.AsobiCheck.reel(reels[name]));
        for (let i = 0; i <= 60; i++) p.draw(main.getContext("2d"), side, side, { t: i / 15, drive: [] });
        out[name] = { sheets: made.reduce((a, c) => a + c.width * c.height, 0) / side / side, longest: Math.max(...made.flatMap((c) => [c.width, c.height])), least: copies[0] };
      }
      console.log(JSON.stringify(out));
    JS
    out, err, status = capture3_utf8(node, "-e", script, File.expand_path("web/paint-check.js", __dir__), PAINT, CHECK, stdin_data: JSON.generate(cases))
    assert status.success?, err
    got = JSON.parse(out)
    got.each { |name, result| assert_operator result["sheets"], :<, 20, "#{name}: canvases' worth of layers"; assert_operator result["longest"], :<=, 16_384, name }
    assert_operator got["thin"]["least"], :>=, 0.499, "thin: at least half a pixel is left of each"
  end

  # Words moving level are on a layer as wide as they are drawn: a font for
  # screens (system-ui) is wider at its own size than at the 999 pixels they
  # are measured at. A click finds them in one box, whatever was drawn last
  # (a small copy of them has the hinted lines of its size). Words drawn far
  # smaller than their size do not lean: it would be seen.
  def test_moving_words_are_as_wide_as_they_are_drawn
    script = <<~JS
      const { Canvas, Recorder, load, leaning, record } = require(process.argv[1]), reels = JSON.parse(require("fs").readFileSync(0, "utf8"));
      const make = () => { const c = Canvas(), x = c.getContext(), wide = (m, by) => { for (const k of ["width", "actualBoundingBoxLeft", "actualBoundingBoxRight"]) m[k] *= by; return m; };
        const measure = (s) => wide(x.measureText(s), parseFloat(x.font) < 100 ? 1.2 : 1), mine = new Proxy(x, { get: (t, k) => k === "measureText" ? measure : t[k], set: (t, k, v) => { t[k] = v; return true; } });
        c.getContext = () => mine; return c; };
      const page = load(process.argv[2], process.argv[3], make), of = (name, on = page) => on.AsobiPaint.prepare(on.AsobiCheck.reel(reels[name]));
      const main = make(), draw = (p, t) => record(() => p.draw(main.getContext("2d"), 400, 300, { t, drive: p.reacts.map(() => 0) }));
      const layers = draw(of("wide"), 0.3).filter((c) => c[0].canvas === main.id && c[1] === "drawImage").map((c) => c[2][3]);
      const hits = ["small first", "small last"].map((name) => { const p = of(name); draw(p, 0); return [142, 150, 158].map((y) => p.hit(193, y).length); });
      const other = load(process.argv[2], process.argv[3], make, undefined, leaning), lean = ["plain", "tiny"].map((name) => draw(of(name, other), 0.3).filter((c) => c[1] === "fillText").map((c) => c[3][1] / c[3][0]));
      console.log(JSON.stringify({ layers, hits, lean }));
    JS
    t = text("Hi", size: 20)
    reels = { "wide" => text("abcdefghij", size: 10).bounce, "small first" => [t.scale(0.01).move(right: 40), t.fade.when_clicked].to_art, "small last" => [t.fade.when_clicked, t.scale(0.01).move(right: 40)].to_art,
              "plain" => text("Hi", size: 20).bounce, "tiny" => text("Hi", size: 5000).scale(0.002).bounce }.transform_values { reel(_1, paper: [400, 300]) }
    out, err, status = capture3_utf8(node, "-e", script, File.expand_path("web/paint-check.js", __dir__), PAINT, CHECK, stdin_data: JSON.generate(reels))
    assert status.success?, err
    got = JSON.parse(out)
    assert_equal 1, got["layers"].size
    assert_operator got["layers"][0], :>=, 10 * 10 / 2 * 1.2, "a layer for all of the words"
    assert_equal got["hits"][0], got["hits"][1], "the same clicks, whichever was drawn last"
    assert_equal [1, 1, 1], got["hits"][0]
    assert_in_delta 5e-4, got["lean"][0][0], 1e-9, "words lean, not to hop"
    assert_equal [0], got["lean"][1], "tiny: level"
  end

  # The topmost shape answers with all the reacts around it, innermost first
  # (a key's too); a shape under no react in front of them blocks them, as in
  # 0.3's SVG. A picture with no click or hover react answers nothing.
  def test_the_topmost_shape_answers_with_the_reacts_around_it
    scene = ["group", [click(at(100, 100, ["draw", 0, 0])), click(at(120, 100, ["draw", 0, 3])), at(90, 100, ["draw", 1, 3]),
                       click(["react", { "turn" => "hover" }, ["react", { "turn" => "key", "key" => "a" }, at(250, 100, ["draw", 1, 0])]]),
                       ["react", { "turn" => "key" }, at(250, 200, ["draw", 1, 0])]]]
    points = [[110, 100], [85, 100], [90, 100], [135, 100], [250, 100], [250, 200], [50, 50]]
    keys = ["group", [["react", { "turn" => "key" }, at(100, 100, ["draw", 0, 0])], at(200, 100, ["draw", 0, 0])]]
    got = paint({ "top" => [moving(scene), {}, points], "keys" => [moving(keys), {}, [[100, 100]]] }, check: true)
    assert_nil got["top"]["error"]
    assert_equal [[1], [], [], [1], [4, 3, 2], [5], []], got["top"]["hits"]
    assert_equal [[]], got["keys"]["hits"]
  end

  # In front of a click: a plain shape blocks it, see-through too (a fill of
  # alpha 0, a fade at 0), and words by their box; a shape's glow, blur and
  # shadow do not. A click in front of a plain shape answers.
  def test_the_shape_in_front_decides
    square = ->(x, y, look = 3) { at(x, y, ["draw", 1, look]) }
    effect = ->(x, y, fx, region) { at(x, y, ["look", { "effects" => [fx], "region" => region }, ["draw", 1, 3]]) }
    scene = ["group", [click(at(50, 50, ["draw", 0, 0])), square[50, 50],
                       click(at(150, 50, ["draw", 0, 0])), square[150, 50, 2],
                       click(at(250, 50, ["draw", 0, 0])), ["word", { "is" => "fade", "every" => 2, "to" => 0 }, square[250, 50], [240, 40, 20, 20]],
                       square[350, 50], click(at(350, 50, ["draw", 0, 0])),
                       click(at(50, 150, ["draw", 0, 0])), effect[85, 150, ["glow", 6, 3], [-30, -30, 60, 60]],
                       click(at(180, 150, ["draw", 0, 0])), effect[215, 150, ["blur", 6], [-30, -30, 60, 60]],
                       click(at(310, 150, ["draw", 0, 0])), effect[345, 150, ["shadow", -25, 0, 2, 1], [-40, -15, 55, 30]],
                       click(at(100, 250, ["draw", 0, 0])), at(100, 250, ["draw", 2, 0])]]
    points = { [50, 50] => [], [50, 65] => [0], [150, 50] => [], [250, 50] => [], [350, 50] => [3],
               [62, 150] => [4], [192, 150] => [5], [318, 150] => [6], [100, 250] => [], [100, 266] => [7] }
    got = paint({ "front" => [moving(scene), { t: 1 }, points.keys] }, check: true)["front"]
    assert_nil got["error"]
    assert_equal points.values, got["hits"], points.keys.zip(got["hits"]).inspect
  end

  # A react node of the scene is one copy; one in a shared part is one
  # wherever it is used; one in a frame is the one at its place in every
  # frame; a hole's react hits where the hole is.
  def test_copies_shared_parts_frames_and_holes
    copies = ["group", [at(50, 50, click(["draw", 0, 0])), at(150, 50, click(["draw", 0, 0])),
                        at(50, 150, ["use", 0]), at(150, 150, ["use", 0])]]
    framed = ["group", [["frames", 0, 2, 0, [0, 0, 400, 300]], ["frames", 1, 1, 0, [0, 0, 400, 300], ["react", { "turn" => "hover" }, ["draw", 0, 3]]]]]
    frames = [[[click(at(100, 100, ["draw", 0, 0]))], [click(at(200, 100, ["draw", 0, 0]))]], [[at(300, 100, ["hole"])]]]
    cases = {
      "copies" => [moving(copies, shared: [click(["draw", 0, 0])]), {}, [[50, 50], [150, 50], [50, 150], [150, 150]]],
      "frame 0" => [moving(framed, frames:), { t: 0.5 }, [[100, 100], [200, 100], [300, 100]]],
      "frame 1" => [moving(framed, frames:), { t: 1.5 }, [[100, 100], [200, 100], [300, 100]]]
    }
    got = paint(cases, check: true)
    got.each { |name, result| assert_nil result["error"], name }
    assert_equal [[0], [1], [2], [2]], got["copies"]["hits"]
    assert_equal [[0], [], [1]], got["frame 0"]["hits"]
    assert_equal [[], [0], [1]], got["frame 1"]["hits"]
    assert_equal %w[click hover], got["frame 0"]["reacts"].map { _1["turn"] }
    assert got["frame 0"]["moving"]
  end

  # A hit follows the shapes as the last draw put them: a square going round
  # on the page's clock (a click around the spin would drive it instead).
  def test_a_hit_follows_a_turning_shape
    scene = at(200, 150, ["word", { "is" => "spin", "every" => 4 }, click(at(50, 0, ["draw", 1, 0])), [-65, -65, 130, 130]])
    points = [[250, 150], [200, 200], [150, 150]]
    got = paint({ "0" => [moving(scene), { t: 0 }, points], "1" => [moving(scene), { t: 1 }, points], "2" => [moving(scene), { t: 2 }, points] }, check: true)
    assert_equal [[0], [], []], got["0"]["hits"]
    assert_equal [[], [0], []], got["1"]["hits"]
    assert_equal [[], [], [0]], got["2"]["hits"]
    assert got["0"]["moving"]
  end

  # Reacts drive the first part under them (drive: the seconds since a click
  # or key, a beat or a hover began, or a value): a click once, then at rest;
  # a hover over and over, or once too; a value to the peak. Under it, the page's clock.
  def test_reacts_drive_their_parts
    pulse = ->(react, x, word = {}) { ["react", react, at(x, 100, ["word", { "is" => "pulse", "every" => 1, "to" => 2, **word }, ["draw", 0, 0], [-40, -40, 80, 80]])] }
    scene = ["group", [pulse[{ "turn" => "click" }, 50], pulse[{ "turn" => "hover" }, 150], pulse[{ "turn" => "value", "from" => "mouse_x" }, 250, { "peak" => 0.5 }],
                       ["later", 0.5, at(350, 100, ["word", { "is" => "pulse", "every" => 1, "to" => 2 }, ["draw", 0, 0], [-40, -40, 80, 80]])],
                       pulse[{ "turn" => "hover", "once" => true }, 200]]]
    cases = { "rest" => [moving(scene), { t: 0, drive: [0, 0, 0, 0] }],
              "going" => [moving(scene), { t: 1, drive: [0.5, 0.25, 0.5, 0.25] }],
              "after" => [moving(scene), { t: 1.25, drive: [1.5, 1.5, 1, 1.5] }] }
    got = paint(cases, check: true)
    radii = got.transform_values { |result| result["arcs"].map { _1[2].round(6) } }
    assert_equal [20, 20, 20, 40, 20], radii["rest"], "at rest; the later at -0.5 s: halfway"
    assert_equal [40, 30, 30, 40, 30], radii["going"], "a click and a value halfway, the hovers a quarter"
    assert_equal [20, 40, 40, 30, 20], radii["after"], "a click done rests; a hover goes on, but not once; a value at 1 is at its peak"
  end

  # --- stage 3: toggles (DESIGN.md section 16, "トグル"). pic.reacts carries
  # the new fields, and a toggle's everys: each every of the first words and
  # frames under it, through a shared part, a frames node's holes and laters.
  def test_reacts_carry_stage_3_s_fields_and_a_toggle_s_everys
    spin = ->(every, child = ["draw", 0, 0]) { ["word", { "is" => "spin", "every" => every }, child, [-20, -20, 40, 40]] }
    room = [-20, -20, 40, 40]
    toggle = ->(key = nil) { { "turn" => key ? "key" : "click", **(key ? { "key" => key } : {}), "toggle" => true } }
    scene = ["group", [["react", { "turn" => "value", "slider" => "size" }, spin[1]],
                       ["react", toggle["1"], ["group", [spin[2], spin[3], spin[2], ["use", 0], ["frames", 0, 1.5, 0, room], spin[4, spin[5]]]]],
                       ["react", { "turn" => "value", "key" => "2", "toggle" => true }, spin[0.5]],
                       ["react", { "turn" => "value", "key" => "a" }, spin[1]],
                       ["react", { "turn" => "value", "beat" => "music" }, spin[1]],
                       ["react", toggle[nil], ["group", [["later", 0.5, ["use", 0]], ["later", 0.25, ["use", 0]]]]],
                       ["frames", 1, 2, 0, room, spin[7]]]]
    frames = [[[["draw", 0, 0]], [["move", 1, 0, ["draw", 0, 0]]]],
              [[["react", toggle[nil], ["hole"]]], [["move", 1, 0, ["react", toggle[nil], ["hole"]]]]]]
    reel = moving(scene, shared: [spin[6]], frames:, values: { sliders: ["size"], toggles: %w[1 2] })
    got = paint({ "fields" => [reel, {}, [[0, 0]]] }, check: true)["fields"]
    assert_nil got["error"]
    reacts = got["reacts"]
    assert_equal [{ "turn" => "value", "slider" => "size" }, { "turn" => "key", "key" => "1", "toggle" => true },
                  { "turn" => "value", "key" => "2", "toggle" => true }, { "turn" => "value", "key" => "a" },
                  { "turn" => "value", "beat" => "music" }, { "turn" => "click", "toggle" => true }, { "turn" => "click", "toggle" => true }],
                 reacts.map { _1.except("length", "everys") }
    assert_equal [nil, [1.5, 2, 3, 4, 6], [0.5], nil, nil, [6], [7]], reacts.map { _1["everys"]&.sort },
                 "a toggle's everys, each once: not the page clock's under a word, the child's of its holes"
    assert_equal [1, 6, 0.5, 1, 1, 6, 7], reacts.map { _1["length"] }
  end

  # A toggle's parts go round while it is on (halt Infinity, or none);
  # switched off at halt seconds, each finishes its own loop and rests.
  def test_a_toggle_s_parts_finish_their_own_loop
    pulse = ->(x, every) { at(x, 100, ["word", { "is" => "pulse", "every" => every, "to" => 2 }, ["draw", 0, 0], [-40, -40, 80, 80]]) }
    scene = ["react", { "turn" => "click", "toggle" => true }, ["group", [pulse[100, 1], pulse[200, 2]]]]
    radius = ->(v, every) { 20 * (1 + (1 - Math.cos(2 * Math::PI * ((v / every) % 1))) / 2) }
    cases = { "on" => [moving(scene), { t: 0, drive: [3.5] }],
              "on, halt far" => [moving(scene), { t: 0, drive: [3.5], halt: [1e300] }],
              "off, both going" => [moving(scene), { t: 0, drive: [2.75], halt: [2.5] }],
              "off, one done" => [moving(scene), { t: 0, drive: [3.5], halt: [2.5] }],
              "off at a loop's end" => [moving(scene), { t: 0, drive: [3.25], halt: [3] }],
              "off, both done" => [moving(scene), { t: 0, drive: [4], halt: [2.5] }] }
    got = paint(cases, check: true).transform_values { |result| result["error"] || result["arcs"].map { _1[2].round(6) } }
    assert_equal [radius[3.5, 1], radius[3.5, 2]].map { _1.round(6) }, got["on"]
    assert_equal got["on"], got["on, halt far"]
    assert_equal [radius[2.75, 1], radius[2.75, 2]].map { _1.round(6) }, got["off, both going"]
    assert_equal [20, radius[3.5, 2].round(6)], got["off, one done"], "every 1 ends at 3, every 2 at 4"
    assert_equal [20, radius[3.25, 2].round(6)], got["off at a loop's end"], "off at 3: every 1 is done then"
    assert_equal [20, 20], got["off, both done"]
  end

  # Parts in beats go by the clock and the drives draw's beat gives, parts in
  # seconds beside them by the page's; without it, all by the page's. A
  # react's beats: its longest loop in beats; a toggle's everys in beats are
  # those below 0 (DESIGN.md section 19).
  def test_parts_in_beats_go_by_the_beat_s_clock
    pulse = ->(x, every) { at(x, 100, ["word", { "is" => "pulse", "every" => every, "to" => 2 }, ["draw", 0, 0], [-40, -40, 80, 80]]) }
    pair = ->(x, beats, seconds) { ["group", [pulse[x, { "beats" => beats }], pulse[x + 50, seconds]]] }
    scene = ["group", [pair[50, 2, 1], ["react", { "turn" => "click" }, pair[150, 2, 1]],
                       ["react", { "turn" => "key", "key" => "1", "toggle" => true }, pair[250, 4, 3]]]]
    reel = moving(scene, tempo: { bpm: 120 }, values: { toggles: ["1"] })
    beat = { t: 0.5, drive: [0.25, 0.5], halt: [Float::MAX, 0.5] }
    got = paint({ "one clock" => [reel, { t: 0.25, drive: [0.5, 1.5] }, [[0, 0]]],
                  "two" => [reel, { t: 0.25, drive: [0.5, 1.5], halt: [Float::MAX, 1.5], beat: }] }, check: true)
    radii = got.transform_values { |result| result["error"] || result["arcs"].map { _1[2].round(6) } }
    assert_equal [30, 30, 40, 40, 30, 40], radii["one clock"], "120 BPM: 2 beats are 1 s, 4 beats 2 s"
    assert_equal [40, 30, 30, 40, 30, 40], radii["two"]
    assert_equal [[1, 1, nil], [3, 2, [-2, 3]]], got["one clock"]["reacts"].map { |r| [r["length"], r["beats"], r["everys"]&.sort] }
  end

  # Toggles switched by 1,000 seeded random presses (test/web/paint-check.js
  # --toggles): each part where q = (v < ceil(h / every - 1e-9) * every ? v
  # : 0) - L puts it at every frame, at each press and each end, and when
  # the player rests the toggle a little late; Ruby's one_by_one bounce and
  # trail orbit under a toggle move on without a jump when switched off, and
  # rest as they were before the first press. Toggles around many holes over
  # many everys are prepared in time, their everys 200,000 in all at most.
  def test_toggles_switched_at_random_follow_the_formula
    red = circle(6).colored(:crimson)
    toggled = lambda do |picture, key|
      r = reel(picture)
      react = key ? { "turn" => "key", "key" => key, "toggle" => true } : { "turn" => "click", "toggle" => true }
      r.merge("scene" => ["react", react, r["scene"]], **(key ? { "values" => { "toggles" => [key] } } : {}))
    end
    reels = { "one_by_one" => { reel: toggled[red.repeat(4).in_row(gap: 4).bounce(every: 1, height: 20).one_by_one, "1"], speed: 4 * 20 / 1.0 },
              "trail" => { reel: toggled[red.orbit(radius: 20, every: 2).trail(4), nil], speed: 2 * Math::PI * 20 / 2 } }
    got = Dir.mktmpdir("asobi-toggles") do |dir|
      file = File.join(dir, "reels.json")
      File.write(file, JSON.generate(reels))
      out, err, status = Timeout.timeout(120) { capture3_utf8(node, File.expand_path("web/paint-check.js", __dir__), "--toggles", PAINT, CHECK, file) }
      assert status.success?, err
      JSON.parse(out)
    end
    formula = got["formula"]
    assert_equal 1000, formula["presses"]
    assert_operator formula["frames"], :>, 50_000
    assert_operator formula["stops"], :>, 100, "switched off and done often"
    assert_operator formula["rests"], :>, 1000
    assert_operator formula["late"], :>, 1000, "done and still driven: the parts rest by the formula"
    assert_empty formula["wrong"]
    assert_operator formula["worst"], :<, 1e-9
    assert_operator formula["fastest"], :<=, 1 + 1e-9, "no part faster than it goes: no jump"
    assert_equal [0.7, 1.2, 1.5, 2], formula["everys"].sort
    { "one_by_one" => [4, [1]], "trail" => [5, [2]] }.each do |name, (shapes, everys)|
      result = got[name]
      assert_equal shapes, result["shapes"], name
      assert_equal everys, result["everys"], name
      assert_operator result["stops"], :>, 10, name
      assert_operator result["late"], :>, 0, name
      assert_operator result["fastest"], :<=, 1 + 1e-9, "#{name}: no jump"
      assert result["restAsBefore"], "#{name}: at rest as before the first press"
      assert result["shifted"], "#{name}: each copy at rest where it was, not at its loop's start"
    end
    crowd = got["crowd"]
    assert_equal 300, crowd["toggles"]
    assert_equal 1 + 49_999 / 50_000.0, crowd["longest"], "the longest every, as with each"
    assert_operator crowd["everys"], :<=, 200_000, "a toggle's everys, 200,000 in all at most"
    assert_operator crowd["everys"], :>, 100_000
    assert_operator crowd["ms"], :<, 3000, "prepared in time"
  end

  # One colour shifting, as Ruby mixes it; a fade on one shape goes on its
  # alpha, on more on a layer; nothing at all at alpha 0.
  def test_colours_and_alphas_of_words
    shift = ["word", { "is" => "shift_color", "every" => 4, "from" => 1, "to" => 3 }, at(100, 100, ["draw", 0, 4]), [80, 80, 40, 40]]
    fade = ->(child) { ["word", { "is" => "fade", "every" => 2, "to" => 0.2 }, child, [0, 0, 400, 300]] }
    cases = { "shift" => [moving(shift), { t: 1 }],
              "fade one" => [moving(fade[at(100, 100, ["draw", 0, 0])]), { t: 1 }],
              "fade two" => [moving(fade[["group", [at(100, 100, ["draw", 0, 0]), at(130, 100, ["draw", 0, 0])]]]), { t: 1 }],
              "flash at rest" => [moving(["word", { "is" => "flash", "every" => 1, "from" => 0, "to" => 1 }, at(100, 100, ["draw", 0, 0]), [80, 80, 40, 40]]), { t: 0 }] }
    got = paint(cases, check: true)
    got.each { |name, result| assert_nil result["error"], name }
    mixed = Asobi::Color.rgba(Asobi::Color.mix("rgb(0, 0, 128)", "rgb(255, 215, 0)", 0.5))
    assert_equal "rgba(#{mixed[0..2].join(",")},1)", got["shift"]["styles"].last
    assert_equal [0.2], got["fade one"]["alphas"].uniq - [1], "the shape's own alpha"
    assert_equal 0, got["fade one"]["layers"]
    assert_equal 1, got["fade two"]["layers"], "two shapes faded together on a layer"
    assert_equal 0, got["flash at rest"]["count"]["arc"].to_i, "nothing drawn at alpha 0"
  end

  # See-through (DESIGN.md section 18, "描き方"): one shape in one colour, or
  # one letter, on its own alpha, whatever moves it, and so shapes that lie 2
  # pixels apart; where one may touch another, all as one on a layer.
  SEEN = { shapes: SHAPES + [["text", "a", 20, 0, "center", 0, 0], ["text", "é", 20, 0, "center", 0, 0], ["text", "が", 20, 0, "center", 0, 0],
                             ["rect", -30, -1, 60, 2], ["circle", 2]],
           looks: LOOKS + [{ "fill" => 0, "stroke" => 1, "width" => 2 }, { "fill_gradient" => 0 }], gradients: [["linear", 0, -20, 0, 20, [0, 1]]] }.freeze

  def see(child, alpha = 0.5) = ["look", { "alpha" => alpha }, child]
  def group(*parts) = ["group", parts]

  # What each scene asks of the canvas at +t+: { name => paint's answer }.
  def seen(scenes, t: 0.5, **tables)
    got = paint(scenes.transform_values { [moving(_1, **SEEN, **tables), { t: }] }, check: true)
    got.each { |name, result| assert_nil result["error"], name }
  end

  def test_one_shape_seen_through_goes_on_its_own_alpha
    dot = ["draw", 0, 0]
    spin = ->(child) { ["word", { "is" => "spin", "every" => 2 }, child, [-60, -60, 120, 120]] }
    fade = ->(child) { ["word", { "is" => "fade", "every" => 1, "to" => 0.4 }, child, [-60, -60, 120, 120]] }
    shift = ["word", { "is" => "shift_color", "every" => 4, "from" => 1, "to" => 3 }, ["draw", 0, 4], [-20, -20, 40, 40]]
    alone = { "a fill" => dot, "a line" => ["draw", 0, 1], "a shifting colour" => shift, "a letter" => ["draw", 4, 0], "a letter's line" => ["draw", 4, 1],
              "a kana" => ["draw", 6, 0], "moved" => at(50, 50, spin[click(["later", 0.25, at(30, 0, dot)])]) }
    layered = { "a fill and a line" => ["draw", 0, 5], "a gradient" => ["draw", 0, 6], "two letters or more" => ["draw", 2, 0], "an accent, maybe over its letter" => ["draw", 5, 0],
                "a look of its own" => ["look", { "blend" => "screen" }, dot] }
    got = seen({ **alone, **layered }.transform_values { at(200, 150, see(_1)) })
    alone.each_key do |name|
      assert_equal 0, got[name]["layers"], name
      assert_equal [0.5, 1], got[name]["alphas"].drop_while { _1 == 1 }, "#{name}: its alpha, and 1 again"
    end
    layered.each_key { |name| assert_operator got[name]["layers"], :>=, 1, name }

    # Each see-through on the way counts, the page's clock and a hole's too.
    through = at(200, 150, see(spin[fade[see(at(20, 0, dot), 0.8)]]))
    hole = ["frames", 0, 1, 0, [0, 0, 400, 300], fade[at(20, 0, dot)]]
    got = seen({ "nested" => through, "hole" => hole }, frames: [[[see(at(200, 150, ["hole"]), 0.25)]]])
    assert_equal [0, 0], got.values.map { _1["layers"] }
    assert_in_delta 0.5 * 0.4 * 0.8, (got["nested"]["alphas"] - [1]).min, 1e-9
    assert_in_delta 0.25 * 0.4, (got["hole"]["alphas"] - [1]).min, 1e-9
    got.each { |name, result| assert_equal 1, result["alphas"].last, "#{name}: nothing after it is see-through" }
  end

  def test_shapes_seen_through_need_no_layer_where_they_lie_apart
    row = ->(step, count = 4, shape = 0) { group(*Array.new(count) { |i| at(i * step, 0, ["draw", shape, i % 2]) }) } # circles 40 wide, every other one a line 2 out
    bars = ->(step) { group(*Array.new(4) { |i| ["place", [Math.sqrt(0.5), Math.sqrt(0.5), -Math.sqrt(0.5), Math.sqrt(0.5), i * step, 0], ["draw", 7, 0]] }) }
    grid = ->(count) { group(*Array.new(count) { |i| at(i % 10 * 8, i / 10 * 8, ["draw", 8, 0]) }) }
    apart = { "in a row" => row[45], "turned, their boxes across each other" => bars[10], "mirrored" => ["place", [-1, 0, 0, 1, 0, 0], row[45]], "64" => grid[64],
              "larger, 3 pixels apart" => ["place", [3, 0, 0, 3, 0, 0], row[43]] }
    near = { "overlapping" => row[30], "touching" => row[42], "in the same place" => row[0], "1 pixel apart" => row[43], "turned, 1 pixel apart" => bars[4.2], "65" => grid[65],
             "smaller, under 2 pixels apart" => ["place", [0.5, 0, 0, 0.5, 0, 0], row[45]],
             "with something that moves" => group(row[45], at(0, 100, ["word", { "is" => "drift", "every" => 1, "dx" => 0, "dy" => -80 }, ["draw", 0, 0], [-20, -100, 40, 120]])),
             "with words" => group(at(0, 0, ["draw", 0, 0]), at(0, 100, ["draw", 4, 0])), "in a group of their own" => group(at(0, 0, row[45]), at(0, 100, ["draw", 0, 0])) }
    got = seen({ **apart, **near }.transform_values { at(60, 100, see(_1)) })
    apart.each_key do |name|
      assert_equal 0, got[name]["layers"], name
      assert_equal [0.5, 1], got[name]["alphas"].drop_while { _1 == 1 }, "#{name}: one alpha for all"
    end
    near.each_key { |name| assert_equal 1, got[name]["layers"], name }
  end

  # A layer is no larger than it was: the room of the word below it, or in a
  # hole, whose room no one knows, that of what the hole draws.
  def test_a_layer_for_what_is_seen_through_is_as_large_as_it_needs
    pair = group(["draw", 0, 0], at(20, 0, ["draw", 0, 0]))
    spin = at(200, 150, see(["word", { "is" => "spin", "every" => 4 }, pair, [-40, -40, 80, 80]]))
    hole = ["frames", 0, 1, 0, [0, 0, 400, 300], pair]
    got = seen({ "spin" => spin, "hole" => hole }, frames: [[[see(at(100, 100, ["hole"]))]]])
    assert_equal [1, 1], got.values.map { _1["layers"] }
    assert_equal [80, 80], got["spin"]["biggest"]
    assert_equal [60, 40], got["hole"]["biggest"], "not the whole canvas"
  end

  # Still letters (DESIGN.md section 18, "描き方"): when a frame drew 256
  # letters or more, each at an angle of its own, those as they were when last
  # drawn go on a sheet and are copied from it. Whatever happens to them, every
  # frame shows what a picture that never drew before shows then (letters checks
  # it; test/web/paint-check.js --letters).
  LETTERS = SEEN.merge(shapes: SEEN[:shapes] + [["text", "a", 40, 0, "center", 0, 0], ["text", "g", 100, 0, "top_left", 0, 0], ["text", "W", 300, 0, "center", 0, 0],
                                                ["text", "a", 3, 0, "center", 0, 0], ["text", "ab", 9, 0, "center", 1, 0, 700, 2]]).freeze

  # +count+ nodes in rows, each at an angle of its own.
  def turned(count, node = ["draw", 4, 0])
    Array.new(count) do |i|
      a = (i + 1) * 0.01
      ["place", [Math.cos(a), Math.sin(a), -Math.sin(a), Math.cos(a), 10 + i % 20 * 19, 10 + i / 20 * 19], node]
    end
  end

  # A word's node, its room the whole view.
  def word(is, child, **fields) = ["word", { "is" => is, "every" => 1, **fields.transform_keys(&:to_s) }, child, [0, 0, 400, 300]]

  # +count+ frames drawn as +how+ says, each a hundredth of a second after the last.
  def frames(count, **how) = Array.new(count) { how }

  # Draws { name => [scenes, frames] }: { name => [how many words each frame
  # copied, how many it put on a sheet, the words it shows, the sheets made in all] }.
  def letters(cases, round: false, **tables)
    input = cases.transform_values do |scenes, steps|
      { reels: scenes.map { moving(_1, **LETTERS, **tables) }, steps: steps.each_with_index.map { |step, i| { t: i / 100.0, **step } }, round: }
    end
    Dir.mktmpdir("asobi-letters") do |dir|
      File.write(file = File.join(dir, "cases.json"), JSON.generate(input, max_nesting: false))
      out, err, status = capture3_utf8(node, File.expand_path("web/paint-check.js", __dir__), "--letters", PAINT, CHECK, file)
      assert status.success?, err
      JSON.parse(out).to_h do |name, result|
        steps = result["steps"]
        steps.each_with_index { |step, i| assert step["same"], "#{name}, frame #{i}: not as a first draw shows it" }
        [name, [*%w[copied kept words].map { |key| steps.map { _1[key] } }, result["sheets"]]]
      end
    end
  end

  def test_letters_that_stay_are_copied_from_a_sheet
    dot = at(200, 250, word("spin", at(30, 0, ["draw", 0, 0])))
    upright = Array.new(400) { |i| at(10 + i % 20 * 19, 10 + i / 20 * 14, ["draw", 4, 0]) }
    got = letters({ "still" => [[group(*turned(300), dot)], frames(6)], "256" => [[group(*turned(256))], frames(5)], "255" => [[group(*turned(255))], frames(5)],
                    "upright" => [[group(*upright, dot)], frames(5)], "all moving" => [[word("spin", group(*turned(300)))], frames(5)],
                    "drawn twice" => [[group(*turned(300))], frames(2)], "a small canvas" => [[group(*turned(300))], frames(5, size: [200, 150])],
                    "asked for hits" => [[click(group(*turned(300)))], frames(6, do: "hit")], "fewer, asked for hits" => [[click(group(*turned(200)))], frames(6, do: "hit")] })
    assert_equal [[0, 0, 0, 300, 300, 300], [0, 0, 300, 0, 0, 0], [300] * 6, 1], got["still"], "counted, looked at, put on the sheet, then copied"
    assert_equal [0, 0, 0, 256, 256], got["256"][0]
    assert_equal [[0] * 5, [0] * 5, [255] * 5, 0], got["255"], "drawn as ever, no sheet made"
    assert_equal [[0] * 5, [0] * 5, [400] * 5, 0], got["upright"], "the browser keeps letters of one angle itself"
    assert_equal [[0] * 5, [0] * 5, [300] * 5, 0], got["all moving"], "nothing to put on a sheet"
    assert_equal 0, got["drawn twice"].last, "no sheet for a still picture"
    assert_equal [0, 0, 0, 300, 300], got["a small canvas"][0]
    assert_equal got["still"], got["asked for hits"]
    assert_equal [0] * 6, got["fewer, asked for hits"][0], "looking for a hit counts no letters"
  end

  # Those with a weight and a spacing beside those without.
  def test_a_sheet_keeps_each_weight_and_spacing
    both = turned(300).each_with_index.map { |(kind, matrix, node), i| [kind, matrix, i.even? ? node : ["draw", 13, 0]] }
    got = letters({ "both" => [[group(*both)], frames(6)], "moved" => [[["react", { "turn" => "click" }, word("drift", group(*both), dx: 40, dy: 0)]], frames(5, drive: [0]) + frames(4, drive: [0.3])] })
    assert_equal [[0, 0, 0, 300, 300, 300], [0, 0, 300, 0, 0, 0], [300] * 6, 1], got["both"]
    assert_equal [0, 0, 0, 300, 300, 0, 0, 300, 300], got["moved"][0]
  end

  def test_letters_leave_the_sheet_when_anything_about_them_changes
    all = group(*turned(300))
    drift = ["react", { "turn" => "click" }, word("drift", all, dx: 40, dy: 0)]
    shift = ["react", { "turn" => "value", "from" => "mouse_x" }, word("shift_color", group(*turned(300, ["draw", 4, 4])), from: 1, to: 3)]
    first = [0, 0, 0, 300, 300]
    got = letters({ "moved" => [[drift], frames(5, drive: [0]) + [0.1, 0.2].map { { drive: [_1] } } + frames(4, drive: [0.3]) + frames(4, drive: [0])],
                    "in another colour" => [[shift], frames(5, drive: [0]) + frames(4, drive: [0.3])],
                    "larger" => [[group(*turned(300, ["draw", 9, 0]))], frames(5) + frames(4, size: [1000, 750]) + frames(4)], "to the side" => [[all], frames(5) + frames(4, size: [900, 600])],
                    "in another font" => [[all], frames(5) + [{ do: "font" }] + frames(3)],
                    "lost with the GPU" => [[group(all, ["look", { "effects" => [["blur", 2]], "region" => [0, 0, 30, 30] }, ["draw", 0, 0]])], frames(5) + [{ do: "lost" }] + frames(4) + [{ do: "back" }] + frames(4)],
                    "with another text" => [[all], frames(5) + [{ do: "text" }] + frames(3)] })
    assert_equal [*first, 0, 0, 0, 0, 300, 300, 0, 0, 300, 300], got["moved"][0], "drawn where they go at once, and copied again where they rest"
    assert_equal [*first, 0, 0, 300, 300], got["in another colour"][0]
    assert_equal [[*first, 0, 0, 300, 300, 0, 0, 300, 300], 3], got["larger"].values_at(0, 3), "the sheet, near full with them, is emptied at each new size"
    assert_equal [*first, 0, 0, 300, 300], got["to the side"][0]
    assert_equal [*first, 0, 0, 300, 300], got["in another font"][0]
    assert_equal [*first, 0, 0, 300, 300, 300, 0, 0, 300, 300, 300], got["lost with the GPU"][0], "a sheet made meanwhile, of a layer lost already, comes back empty"
    assert_equal [*first, 0, 0, 300, 300], got["with another text"][0]
  end

  # What stays as it was: lines, gradients, letters over 256 pixels, words of
  # a part used here and there (which look moved each time), and those whose
  # widths the browser rounds (not where they were measured).
  def test_what_a_sheet_does_not_take
    others = [["draw", 4, 1], ["draw", 4, 5], ["draw", 4, 6], ["draw", 11, 0]].each_with_index.map { |node, i| at(100 + 50 * i, 250, node) }
    twice = group(["use", 0], ["use", 0], at(40, 0, ["use", 0]))
    got = letters({ "others" => [[group(*turned(260), *others)], frames(6)], "a shared part" => [[group(*turned(300, ["use", 0]))], frames(6)],
                    "a part here twice, and there" => [[group(*turned(300), at(100, 250, twice))], frames(30)] }, shared: [["draw", 4, 0]])
    assert_equal [0, 0, 0, 260, 260, 260], got["others"][0]
    assert_equal [260 + 5] * 6, got["others"][2], "one filled and lined"
    assert_equal [0] * 6, got["a shared part"][0]
    assert_equal [[300] * 27, 300], [got["a part here twice, and there"][0].drop(3), got["a part here twice, and there"][1].sum], "the part itself never put there"
    small = { "small" => [[group(*turned(300, ["draw", 12, 0]))], frames(5, size: [1600, 1200])] }
    assert_equal [0, 0, 0, 300, 300], letters(small)["small"][0]
    assert_equal [0] * 5, letters(small, round: true)["small"][0]
  end

  # In a layer, which starts where it needs to, each on its own alpha, in
  # frames shown in turn and in a hole.
  def test_still_letters_wherever_they_are
    glowing = at(100, 80, ["look", { "effects" => [["glow", 2]], "region" => [-20, -20, 300, 220] }, ["place", [0.7, 0, 0, 0.7, 0, 0], group(*turned(300))]])
    fading = turned(300).each_with_index.map { |node, i| ["word", { "is" => "fade", "every" => 1, "to" => 0.2, "delay" => (i + 1) / 300.0 }, node, [0, 0, 400, 300]] }
    flip = [turned(300), turned(300).map { |node| at(3, 5, node) }]
    got = letters({ "in a layer" => [[glowing], frames(6)], "fading" => [[group(*fading)], frames(6)],
                    "in turn" => [[["frames", 0, 0.02, 0, [0, 0, 400, 300]]], frames(10)], "in a hole" => [[["frames", 1, 1, 0, [0, 0, 400, 300], group(*turned(300))]], frames(6)] },
                  frames: [flip, [[at(20, 10, ["hole"])]]])
    ["in a layer", "fading", "in a hole"].each { |name| assert_equal [0, 0, 0, 300, 300, 300], got[name][0], name }
    assert_equal [0, 0, 0, 0, 0, 300, 300, 300, 300, 300], got["in turn"][0], "each frame's letters stay while the other's show"
  end

  # More letters than a sheet holds: those that fit are copied, the others
  # drawn. A sheet full of places letters have left is emptied. A letter that
  # leaves before it is copied once must stay a frame longer the next time, so
  # that one which never rests is not put there again and again.
  def test_a_full_sheet
    rest = ->(at) { frames(6, drive: [at]) }
    small, large = [4, 9].map { |shape| ["react", { "turn" => "click" }, word("drift", group(*turned(300, ["draw", shape, 0])), dx: 40, dy: 0)] }
    got = letters({ "too many" => [[group(*turned(300, ["draw", 10, 0]))], frames(8)], "again and again" => [[large], [0, 0.1, 0.2, 0.3, 0.4, 0.5].cycle.first(24).flat_map(&rest)],
                    "every other frame" => [[small], Array.new(120) { |i| { drive: [i / 2 % 40 / 100.0] } } + rest[0.5] + rest[0.6]] })
    copied, kept, words, sheets = got["too many"]
    assert_includes 50..200, copied.last
    assert_equal [copied.last] * 5, copied.last(5), "the same ones each frame"
    assert_equal copied.last, kept.sum, "each put there once"
    assert_equal [300] * 8, words
    assert_equal 1, sheets
    got["again and again"][0].each_slice(6).each_with_index { |copied, i| assert_equal 300, copied.last, "at rest for the #{i + 1}th time" }
    copied, kept, = got["every other frame"]
    assert_equal [300, 0], [kept.first(60).sum, kept[60...120].sum], "each put there for nothing once"
    assert_equal [0, 0, 0, 300, 300, 300, 0, 0, 300, 300, 300, 300], copied.last(12), "a rest: one frame longer, then as ever"
  end

  # Each picture of a page has a sheet of its own; one drawn on two canvases
  # in turn, or on another for once (a still image), is right on both.
  def test_pictures_side_by_side
    a = group(*turned(300))
    b = group(*turned(300, ["draw", 5, 3]))
    pair = [{ of: 0, on: 0 }, { of: 1, on: 1 }]
    got = letters({ "two pictures" => [[a, b], pair * 5], "two windows" => [[a], [{ on: 0 }, { on: 1, size: [1200, 900] }] * 5],
                    "a still image" => [[a], frames(5) + [{ on: 1, size: [1600, 1200] }] + frames(4)] })
    assert_equal [[0] * 6 + [300] * 4, 2], got["two pictures"].values_at(0, 3)
    assert_equal [0] * 10, got["two windows"][0]
    assert_equal [0, 0, 0, 300, 300, 0, 0, 0, 300, 300], got["a still image"][0]
  end

  # Under prefers-reduced-motion (DESIGN.md section 16, ④ の細部), a flash
  # never fades out: it swings a quarter as far, kept on its bright side (the
  # higher of from and to). The page's own setting, as the browser keeps it
  # (matchMedia); without one, or off, a flash as before. A fade as it is.
  def test_a_flash_swings_a_quarter_under_reduced_motion
    script = <<~JS
      const fs = require("fs"), vm = require("vm"), { Recorder, Path2D } = require(process.argv[1]);
      const reels = JSON.parse(fs.readFileSync(0, "utf8"));
      const alphas = (calm, reel) => {
        const sb = { Path2D, document: { createElement: () => Recorder() } };
        if (calm !== null) sb.matchMedia = (q) => ({ matches: calm && q === "(prefers-reduced-motion: reduce)" });
        sb.window = sb;
        vm.createContext(sb);
        vm.runInContext(fs.readFileSync(process.argv[2], "utf8"), sb);
        const pic = sb.AsobiPaint.prepare(reel), c = Recorder(400, 300);
        return [0, 0.25, 0.5, 0.75].map((t) => { pic.draw(c.getContext(), 400, 300, { t }); return c.shapes.filter((s) => s.path === "arc").map((s) => s.alpha)[0] ?? 0; });
      };
      const out = {};
      for (const k in reels) out[k] = { none: alphas(null, reels[k]), off: alphas(false, reels[k]), calm: alphas(true, reels[k]) };
      console.log(JSON.stringify(out));
    JS
    word = ->(is, **o) { moving(["word", { "is" => is, "every" => 1, **o.transform_keys(&:to_s) }, at(100, 100, ["draw", 0, 0]), [80, 80, 40, 40]]) }
    reels = { "flash" => word["flash", from: 0, to: 1], "dims" => word["flash", from: 0.8, to: 0.2], "fade" => word["fade", to: 0.2] }
    out, err, status = capture3_utf8(node, "-e", script, File.expand_path("web/paint-check.js", __dir__), PAINT, stdin_data: JSON.generate(reels))
    assert status.success?, err
    got = JSON.parse(out)
    flash = [0.0, 0.75**2, 0.5**2, 0.25**2]
    near = ->(want, got, what) { want.zip(got) { |w, g| assert_in_delta w, g, 1e-9, what } }
    near.(flash, got["flash"]["none"], "no matchMedia: as before")
    near.(flash, got["flash"]["off"], "the setting off: as before")
    near.(flash.map { 1 - (1 - _1) / 4.0 }, got["flash"]["calm"], "calm: from 0.75 up to 1, never out")
    dims = [0.8, 0.8 - 0.6 * 0.75**2, 0.8 - 0.6 * 0.5**2, 0.8 - 0.6 * 0.25**2]
    near.(dims, got["dims"]["off"], "a flash from 0.8 down to 0.2")
    near.(dims.map { 0.8 - (0.8 - _1) / 4.0 }, got["dims"]["calm"], "calm: a quarter of it, from 0.8 (its bright side)")
    assert_equal got["fade"]["off"], got["fade"]["calm"], "a fade as it is"
  end

  # Moving reels made to cost much or to break the numbers, within check.js's
  # rules (paint-safe.js draws them after the check, at 10⁶ seconds and more).
  def strange_moving_reels
    everywhere = [-1e300, -1e300, 2e300, 2e300]
    word = ->(is, child, **o) { ["word", { "is" => is, "every" => 1, **o.transform_keys(&:to_s) }, child, everywhere] }
    dot = ["draw", 0, 0]
    many = ["group", [dot, ["move", 3, 0, ["draw", 0, 1]], ["draw", 2, 0]]]
    {
      "huge" => ["group", [word["pulse", dot, to: 1e300], word["orbit", dot, radius: 1e308], word["bounce", many, height: -1e308],
                           word["drift", dot, dx: 1e308, dy: -1e308], word["sway", dot, by: 1e308], word["spin", dot, every: 1e-300],
                           word["spin", dot, every: 1e300, delay: 1e300], ["later", 1e300, word["pulse", many, to: 3]]]],
      "faded" => ["group", [word["fade", many, to: 0.5], word["flash", ["look", { "effects" => [["glow", 1e6]], "region" => everywhere }, many], from: 0.2, to: 0.9],
                            word["fade", word["fade", dot, to: 0], from: 1, to: 0.5], word["shift_color", ["draw", 0, 4], from: 2, to: 3]]],
      "reacts" => ["group", [["react", { "turn" => "value", "from" => "mic", "what" => "low" }, word["pulse", dot, to: 2, peak: 1e-300]],
                             ["react", { "turn" => "click" }, ["react", { "turn" => "hover" }, ["frames", 1, 1e-300, 0, [0, 0, 1, 1], many]]],
                             ["react", { "turn" => "beat", "from" => "music" }, ["later", 0.5, ["frames", 0, 1, 1e300, [0, 0, 1, 1]]]]]],
      "holes" => ["group", [["frames", 0, 3, 0, [0, 0, 1, 1]], ["use", 1],
                            ["frames", 1, 2, 0.5, [-5, -5, 10, 10], ["frames", 1, 1, 0, [0, 0, 1, 1], ["use", 0]]]]]
    }.transform_values do |scene|
      moving(scene, shared: [word["spin", many], ["group", [["use", 0], ["later", 0.25, ["use", 0]]]]],
                    frames: [[[dot], [["move", 2, 0, ["draw", 1, 1]], dot]],
                             [[["move", 1, 0, ["hole"]], ["react", { "turn" => "key" }, ["hole"]]],
                              [["frames", 0, 1, 0, [0, 0, 1, 1]], word["spin", ["hole"]]]]])
    end
  end

  # --- 0.5.0's items and tracks (DESIGN.md section 18, "コマの新しい書き方"):
  # they draw what their frames written out in whole do (tools/canvas/whole.rb,
  # from the page alone): the same calls, with the same numbers and colours, in
  # the same order (test/web/same-check.js).

  SAME = File.expand_path("web/same-check.js", __dir__)

  def track(*numbers, way: 1, unit: 1000) = WholeReel.text(numbers.map { (_1 * unit).round }, way:, unit:)
  def items(count, *items, **more) = { "n" => count, "items" => items, **more.transform_keys(&:to_s) }

  # Draws each reel and its whole frames at +moments+ ([[t, drive], ...]) and
  # asks for hits ([[x, y], ...]); { name => { calls, hits, layers, differ } }.
  def same(pairs, **options)
    list = pairs.map do |name, (r, moments, hits)|
      { name:, a: r, b: WholeReel.of(r), moments: moments.map { |t, drive| { t:, drive: } }, hits: hits || [], **options }
    end
    out, err, status = capture3_utf8(node, SAME, PAINT, CHECK, stdin_data: JSON.generate(list, max_nesting: false))
    assert status.success?, err
    JSON.parse(out).each { |name, result| assert_empty result["differ"], name }
  end

  ITEM_TABLES = {
    colors: [*COLORS, [[2], 20, 60, 1], [255, [2], [2], [3]]],
    gradients: [["linear", [5], 0, [9], 10, [4, 1]], ["radial", [5], 0, [9], [0, 5, 4]], ["linear", 0, 0, 30, 0, [0, 1]]],
    looks: [*LOOKS, { "fill" => 4 }, { "fill" => 5, "stroke" => 4, "width" => [8] }, { "fill_gradient" => 0 },
            { "stroke_gradient" => 1, "width" => 6 }, { "fill" => 0, "stroke" => 1, "width" => [8] }],
    shapes: [*SHAPES, ["circle", [9]], ["ellipse", [9], 12], ["rect", [10], -8, [11], 16],
             ["path", [0, [5], 0, 1, 30, [9], 2, [4], 20, 5, [9], [10], 3, 3, 0, [4], 9, 9, 4], "evenodd"],
             ["text", "Ruby", [9], 0, "center", [5], 0], ["text", "still", 12, 0, "top_left", [5], [4]]],
    shared: [["draw", 0, 1], ["group", [["move", [5], 0, ["draw", 4, 5]], ["draw", 1, 3]]]]
  }.freeze

  # Tracks in every place they may be, in one part of four frames; the part three
  # times in the picture, each at a frame of its own, and at moments back and forth.
  def test_items_draw_as_their_whole_frames
    tracks = [track(40, 60, 80, 70), track(30, 45, 20, 25), track(220, 10, 0, 255, unit: 1), track(1, 0.5, 0.25, 0.75), track(8, 9.5, 12, 7, way: 2),
              track(-20, -10, 0, 5, way: 0), track(1, 1.5, 0.75, 2), track(0.2, 0.4, 0.8, 0.1), track(2, 5, 1, 3), track(20, 30, 40, 24),
              track(-30, -28, -40, -35), track(60, 56, 80, 70)]
    dot = ->(shape, look) { ["move", [0], [1], ["draw", shape, look]] }
    at = ->(x, y, look, node) { ["move", x, y, ["look", look, node]] }
    far = [-200, -200, 600, 600]
    nodes = [
      ["draw", 0, 5], dot[0, 0], dot[4, 6], dot[5, 7], dot[6, 8], dot[7, 9], dot[8, 5], dot[9, 0],
      ["place", [[6], [7], 0, [6], [0], [1]], ["group", [["draw", 0, 7], ["move", 50, [5], ["draw", 6, 5]]]]],
      at[150, 100, { "alpha" => [7], "effects" => [["glow", [8], 5], ["shadow", [5], [4], [8], 4]], "region" => [[10], -30, [11], 60] }, dot[4, 5]],
      at[350, 100, { "alpha" => 0.5 }, ["group", [["use", 1], ["move", 40, 0, ["use", 1]]]]],
      at[350, 200, { "effects" => [["shadow", [4], 2, [8], 4]], "region" => far }, ["draw", 0, 0]],
      at[250, 100, { "sheet" => [0, [10], -30, [11], 60], "effects" => [["blur", [8]], ["clip", ["move", [5], 0, ["draw", 4, 0]]]], "region" => [-60, -40, 120, 80] },
         ["tiles", [["draw", 6, 0], ["draw", 4, 3]]]],
      at[100, 200, { "effects" => [["tile", ["draw", 4, 0]], ["clip", ["group", [["draw", 4, 0], dot[0, 0]]]]], "region" => [-60, -40, 200, 90], "blend" => "screen" }, ["use", 1]],
      ["move", 300, 200, ["use", 1]], ["use", 0],
      ["word", { "is" => "spin", "every" => 2 }, ["move", [0], 0, ["draw", 4, 5]], far],
      ["word", { "is" => "shift_color", "every" => 2, "from" => 0, "to" => 1 }, dot[4, 4], far],
      ["word", { "is" => "fade", "every" => 1, "to" => 0.2 }, dot[1, 9], far], ["word", { "is" => "fade", "every" => 1, "to" => 0.2 }, dot[4, 5], far],
      ["later", 0.2, ["word", { "is" => "pulse", "every" => 1, "to" => 2 }, dot[4, 5], far]]
    ]
    copy = ->(every, delay) { ["frames", 0, every, delay, [0, 0, 400, 300]] }
    scene = ["group", [copy[2, 0], ["move", 30, 40, copy[2, 0.5]], copy[3, 0.25]]]
    reel = moving(scene, tracks:, frames: [items(4, *nodes.map { [0, 3, _1] })], **ITEM_TABLES)
    got = same({ "every place" => [reel, [0, 0.5, 1.99, 0.25, 0.25, 1, 1.5, 3.3, 0].map { [_1] }, [[60, 45], [110, 85], [250, 100], [300, 200], [5, 5]]] })
    assert_operator got["every place"]["calls"], :>, 1500
  end

  # Items that come, go and change places in 200 frames, around the ends of the
  # 64 frames the painter keeps together; the frame shown is every one near them.
  def test_items_come_and_go
    path = Array.new(200) { |t| 50 + (30 * Math.sin(t / 9.0)).round(2) }
    node = ->(k, look) { ["move", [k], 20 * k, ["draw", 3, look]] }
    lives = [[0, 199], [0, 63], [63, 64], [64, 64], [64, 127], [127, 128], [128, 199], [0, 0], [199, 199], [100, 150]]
    list = lives.each_with_index.map { |(a, z), k| [a, z, node[k, k % 4 == 2 ? 0 : k % 4]] }
    reel = moving(["frames", 0, 200, 0, [0, 0, 400, 300]], tracks: lives.map { |a, z| track(*path[a..z]) }, frames: [items(200, *list)])
    moments = [0, 1, 62, 63, 64, 65, 126, 127, 128, 129, 198, 199, 200, 100, 150, 151, 99, 0].map { [_1 + 0.5] }
    got = same({ "come and go" => [reel, moments, [[50, 0], [60, 120]]] })
    assert_operator got["come and go"]["calls"], :>, 50
    empty = moving(["group", [["frames", 0, 1, 0, [0, 0, 1, 1]], ["frames", 1, 2, 0, [0, 0, 1, 1]], ["draw", 0, 0]]],
                   frames: [items(3), items(2, [1, 1, ["draw", 1, 0]])])
    same({ "nothing there" => [empty, [[0], [0.4], [1.2]]] })
  end

  # Holes: what is in one is at the frame of the node that has it, not at the
  # one of the part around the hole, also where a part of its own items is.
  def test_holes_among_items
    tracks = [track(10, 60, 110, 160), track(0, 40, 80), track(1, 2, 3), track(30, 10)]
    ring = items(3, [0, 2, ["group", [["move", 20, [1], ["hole"]], ["place", [[2], 0, 0, 1, 100, 100], ["draw", 3, 1]]]]],
                 [0, 1, ["move", 250, [3], ["hole"]]], [2, 2, ["hole"]])
    child = ["group", [["move", [0], 5, ["draw", 0, 0]], ["draw", 1, 3]]]
    outer = items(4, [0, 3, ["group", [["frames", 0, 1.5, 0, [0, 0, 400, 300], child], ["move", [0], 200, ["draw", 1, 0]]]]],
                  [1, 3, ["frames", 0, 0.7, 0.1, [0, 0, 400, 300], ["move", 0, [1], ["draw", 1, 1]]]])
    scene = ["frames", 1, 4, 0, [0, 0, 400, 300]]
    twice = ["frames", 0, 3, 0, [0, 0, 400, 300], scene]
    moments = [0, 0.6, 1.2, 1.7, 2.3, 3.1, 3.9, 0.6].map { [_1] }
    hits = [[30, 5], [80, 45], [130, 85], [250, 35]]
    got = same({ "in items" => [moving(scene, tracks:, frames: [ring, outer]), moments, hits],
                 "in the scene" => [moving(twice, tracks:, frames: [ring, outer]), moments, hits] })
    got.each { |name, result| assert_operator result["calls"], :>, 60, name }
  end

  # See-through circles that tracks bring together, from far apart until one
  # lies on the other: each on its own alpha while they are 2 pixels apart, on a
  # layer as one where they may touch, by where they are in the frame shown and
  # not in the one drawn before it. The same where a track makes one larger, its
  # line wider, or all of them smaller.
  def test_shapes_seen_through_that_tracks_bring_together
    tracks = [track(*(0..20).map { 120 - 5 * _1 }), track(*(0..20).map { 5 + 2 * _1 }), track(*(0..20).map { 2 + 2 * _1 }), track(*(0..20).map { 1 - 0.04 * _1 })]
    tables = { tracks:, shapes: [*SHAPES, ["circle", [1]]], looks: [*LOOKS, { "stroke" => 1, "width" => [2] }] }
    dot = ["draw", 0, 0]
    pairs = { "one nearer" => [group(dot, at([0], 0, dot)), 16], "one larger" => [group(dot, at(60, 0, ["draw", 4, 0])), 17], "one's line wider" => [group(dot, at(62, 0, ["draw", 0, 5])), 19],
              "all smaller" => [["place", [[3], 0, 0, [3], 0, 0], group(dot, at(44, 0, dot))], 12] }
    shown = [0, 20, 0, 16, 15, 17, 11, 12, 19, 20, 1, 18, 16, 17, 3, 20]
    got = same(pairs.transform_values do |shapes, _|
      reel = moving(["frames", 0, 21, 0, [0, 0, 400, 300]], frames: [items(21, [0, 20, at(100, 100, see(shapes))])], **tables)
      [reel, shown.map { [_1 + 0.5] }, [[100, 100], [180, 100]]]
    end)
    pairs.each { |name, (_, meet)| assert_equal shown.map { _1 < meet ? 0 : 1 }, got[name]["layers"], name }

    # one shared part, first at a frame of its own, then ten frames before that, then as at first
    twice = see(group(["use", 0], at(0, 100, ["frames", 0, 21, 10, [0, 0, 400, 300]]), at(0, 150, see(["use", 0]))))
    reel = moving(["frames", 1, 21, 0, [0, 0, 400, 300]], shared: [group(dot, at([0], 0, dot))], frames: [items(21, [0, 20, ["use", 0]]), items(21, [0, 20, at(100, 50, twice)])], **tables)
    got = same({ "at two frames in turn" => [reel, shown.map { [_1 + 0.5] }] })
    assert_equal [1, 2], got["at two frames in turn"]["layers"].uniq.sort, "the last one as one, or each alone"
  end

  # A react is the one at its place in the first frame of its item, all its
  # life: the same reacts as in whole frames, the same hits, driven the same.
  def test_reacts_among_items
    tracks = [track(100, 150, 200, 250), track(100, 90, 80), track(20, 30), track(60, 70, 80, 90), track(230, 250)]
    pulse = ->(node, every = 1) { ["word", { "is" => "pulse", "every" => every, "to" => 2 }, node, [-300, -300, 900, 900]] }
    hover = ->(node) { ["react", { "turn" => "hover" }, node] }
    parts = [
      # one all along, one from the second frame, one more in the last (behind them, so that it is the first there: a new item each)
      items(4, [0, 2, click(pulse[["move", [1], 50, ["draw", 0, 0]]])], [3, 3, hover[["move", 20, 20, ["draw", 0, 1]]]], [1, 2, hover[["move", [2], 150, ["draw", 0, 3]]]],
            [3, 3, click(pulse[["move", 70, 50, ["draw", 0, 0]], 2])], [0, 3, ["move", [0], 250, ["draw", 1, 0]]]),
      # two in one item, one under a look's window and one in what it cuts, and a toggle
      items(4, [0, 3, ["look", { "effects" => [["clip", click(["place", [3, 0, 0, 3, [0], 100], ["draw", 0, 0]])]], "region" => [0, 0, 400, 300] },
                       hover[["move", [3], 100, ["draw", 1, 3]]]]],
            [0, 3, ["react", { "turn" => "click", "toggle" => true },
                    ["group", [pulse[["move", [0], 200, ["draw", 0, 0]], 1.5], pulse[["move", [3], 200, ["draw", 1, 0]], 0.5]]]]]),
      # one in front of another, and a plain shape in front of both later
      items(4, [0, 3, click(["move", [0], 50, ["draw", 0, 0]])], [0, 2, hover[["move", [1], 50, ["draw", 0, 3]]]], [2, 3, ["move", [4], 50, ["draw", 1, 3]]])
    ]
    hits = [100, 110, 150, 210, 225, 90, 80, 70].map { [_1, 50] } + [65, 85, 100, 250].map { [_1, 200] } +
           [[20, 150], [30, 150], [20, 20], [60, 100], [90, 100], [250, 250]]
    moments = [0, 1.1, 2.4, 3.2, 1.3, 0.2].flat_map { |t| [[t, 0], [t, 0.3]] }
    pairs = parts.each_with_index.to_h { |part, i| ["part #{i}", [moving(["frames", 0, 4, 0, [0, 0, 400, 300]], tracks:, frames: [part]), moments, hits]] }
    got = same(pairs, reacts: true)
    got.each { |name, result| assert_operator result["hits"], :>, 12, name }
    names = paint({ "part 0" => [pairs["part 0"][0], { t: 3 }, []] }, check: true)["part 0"]["reacts"]
    assert_equal %w[click hover], names.map { _1["turn"] }.uniq
  end

  # Reels of a few frames made at random (CanvasFuzz::Items), those the page
  # accepts: tracks of all kinds in all places, five parts deep.
  def test_items_at_random_draw_as_their_whole_frames
    random = Random.new(18)
    reels = CanvasFuzz.items_cases(count: 500, seed: 18).map { JSON.parse(_1) }.select(&:first).map(&:last)
    pairs = reels.each_with_index.to_h do |r, i|
      r["frames"].each { _1.delete("between") if _1.is_a?(Hash) } # (whole frames have none)
      moments = Array.new(5) { [random.rand(0.0..3.0).round(3), random.rand(0.0..1.0).round(3)] }
      [i.to_s, [r.merge("view" => [-60, -60, 120, 120]), moments, Array.new(5) { [random.rand(400), random.rand(300)] }]]
    end
    assert_operator pairs.size, :>, 200
    assert_operator same(pairs).sum { |_, result| result["calls"] }, :>, 10_000
  end

  # Between two frames when a value moves the part and it says so: every number
  # goes straight from the one to the other, within the item's own life; which
  # items are there is as in the frame nearer. Not on the clock, nor unsaid.
  def test_a_value_between_two_frames
    tracks = [track(0, 10, 20, 30, 40), track(100, 200), track(10, 20, 30, 40, 50), track(220, 100, 0, 0, 0, unit: 1)]
    tables = { tracks:, shapes: [*SHAPES, ["circle", [2]]], colors: [*COLORS, [[3], 20, 60, 1]], looks: [*LOOKS, { "fill" => 4 }] }
    list = [[0, 4, ["move", [0], 50, ["draw", 4, 5]]], [2, 3, ["move", [1], 100, ["draw", 0, 3]]], [3, 3, ["move", 300, 200, ["draw", 0, 3]]]]
    frames = ["frames", 0, 2, 0, [0, 0, 400, 300]]
    slider = ["react", { "turn" => "value", "from" => "mouse_x" }, frames]
    draw = lambda do |scene, options, **more|
      got = paint({ "it" => [moving(scene, frames: [items(5, *list, **more)], **tables), options] }, check: true)["it"]
      assert_nil got["error"]
      [got["arcs"].map { |circle| circle.map { _1.round(9) } }, got["styles"].grep(/20,60/).last]
    end
    a = ->(x) { [x, 50, 10 + x] }
    { 0 => [[a[0]], 220], 0.1 => [[a[4]], 172], 0.375 => [[a[15], [100, 100, 20]], 50], 0.6 => [[a[24], [140, 100, 20]], 0],
      0.8 => [[a[32], [200, 100, 20], [300, 200, 20]], 0], 1 => [[a[40]], 0] }.each do |value, (circles, red)|
      assert_equal [circles, "rgba(#{red},20,60,1)"], draw[slider, { drive: [value] }, between: true], "at #{value}"
    end
    assert_equal [[a[0]], "rgba(220,20,60,1)"], draw[slider, { drive: [0.1] }], "the nearer frame"
    assert_equal [[a[10]], "rgba(100,20,60,1)"], draw[frames, { t: 0.7 }, between: true], "on the clock"
  end

  # What stays the same in an item is made once: words are measured once however
  # they are moved, a path is kept; a shape with a track is made anew.
  def test_what_an_item_keeps_is_made_once
    tracks = [track(*(0..9)), track(*(10..19))]
    shapes = [["text", "Ruby", 20, 0, "center", 0, 0], ["text", "Ruby", [1], 0, "center", 0, 0], ["path", [0, 0, 0, 1, 9, 9, 1, 0, 9, 4], "nonzero"], ["ellipse", 5, [1]]]
    script = <<~JS
      const { Recorder, Path2D, load } = require(process.argv[1]), reel = JSON.parse(require("fs").readFileSync(0, "utf8"));
      let words = 0, paths = 0;
      const make = () => { const c = Recorder(400, 300), x = c.getContext("2d"), f = x.measureText; x.measureText = (s) => { words++; return f(s); }; return c; };
      const page = load(process.argv[2], process.argv[3], make);
      page.Path2D = class extends Path2D { constructor() { super(); paths++; } };
      const out = [0, 1, 2, 3].map((k) => {
        reel.frames[0].items = [[0, 9, ["move", [0], 0, ["draw", k, 0]]]];
        const c = make(), p = page.AsobiPaint.prepare(page.AsobiCheck.reel(reel));
        words = paths = 0;
        for (let t = 0; t < 20; t++) p.draw(c.getContext("2d"), 400, 300, { t: t / 10 });
        return [words, paths];
      });
      console.log(JSON.stringify(out));
    JS
    r = moving(["frames", 0, 1, 0, [0, 0, 400, 300]], tracks:, shapes:, frames: [items(10)])
    out, err, status = capture3_utf8(node, "-e", script, File.expand_path("web/paint-check.js", __dir__), PAINT, CHECK, stdin_data: JSON.generate(r))
    assert status.success?, err
    assert_equal [[2, 20], [40, 20], [0, 1], [0, 20]], JSON.parse(out), "[words measured, paths made] in 20 frames (words that move: a path cuts their layer)"
  end

  SAFE = File.expand_path("web/paint-safe.js", __dir__)
  MORE = %w[corpus kinds].map { File.expand_path("../tmp/canvas/#{_1}", __dir__) } # rake canvas_fixtures, when made
  EXTRA_SEED = 7
  EXTRA_COUNT = 5000
  VALUES_COUNT = 1000 # stage 3's sliders and toggles at random (CanvasFuzz.values_cases)

  # Every reel check.js accepts paints safely (test/web/paint-safe.js): the
  # reels broken at random that canvas_check_test.rb uses, more of them, its
  # moving reels and those broken at random, stage 3's sliders and toggles
  # at random, reels with sizes that overflow,
  # the strange moving reels above, many letters, and the reels asobi makes, each at 640 x 400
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
      strange_moving_reels.each { |name, r| File.write(File.join(dir, "good", "strange-#{name}.json"), JSON.generate(r)) }
      huge = turned(300).each_with_index.map { |place, i| ["place", place[1].map { _1 * 10.0**(i % 15 * 10) }, ["draw", i.even? ? 4 : 11, 0]] }
      File.write(File.join(dir, "good", "letters.json"), JSON.generate(moving(group(*turned(300), word("spin", at(50, 0, ["draw", 0, 0]))), **LETTERS)))
      File.write(File.join(dir, "good", "letters-huge.json"), JSON.generate(moving(group(*huge, word("spin", ["draw", 0, 0])), **LETTERS)))
      # canvas_check_test.rb's moving reels, good and broken at random (required
      # here, not at the top, so that this file run alone runs none of its tests)
      require_relative "canvas_check_test"
      check_cases = CanvasCheckTest.new("moving reels")
      check_cases.moving_reels.each { |name, r| File.write(File.join(dir, "good", "moving-#{name}.json"), JSON.generate(r)) }
      moving_cases = check_cases.moving_cases +
                     CanvasFuzz.values_cases(count: VALUES_COUNT, seed: CanvasFuzz::SEED + 5).map { JSON.generate(JSON.parse(_1)[1]) }
      File.write(File.join(dir, "moving.jsonl"), "#{moving_cases.join("\n")}\n")
      cases = CanvasFuzz.cases(bases) + CanvasFuzz.cases(bases, count: EXTRA_COUNT, seed: EXTRA_SEED)
      File.write(File.join(dir, "cases.jsonl"), "#{cases.join("\n")}\n")
      out, err, status = Timeout.timeout(120) { capture3_utf8(node_path, SAFE, PAINT, CHECK, dir, *MORE.select { File.directory?(_1) }) }
      assert status.success?, err
      got = JSON.parse(out)
      assert_empty got["failures"].first(5), "reels painted unsafely"
      # The broken reels alone make more than 400 the check accepts (CI has no
      # tmp/canvas); rake canvas_fixtures adds the reels asobi makes.
      assert_operator got["accepted"], :>, 400, "the fuzz makes reels the check accepts"
      assert_equal got["accepted"] * 8, got["draws"]
      assert_operator got["moving"], :>=, strange_moving_reels.size + check_cases.moving_reels.size, "moving reels, at 10⁶ seconds and more"
      assert_operator got["sheets"], :>=, 16, "the two reels of letters, each time they are drawn"
      assert_equal cases.size + moving_cases.size + 4 + strange_moving_reels.size + check_cases.moving_reels.size + bases.size,
                   got["accepted"] + got["refused"] - MORE.select { File.directory?(_1) }.sum { Dir.glob("#{_1}/*.json").size }
      puts "\npaint-safe: #{got["accepted"]} accepted (#{got["moving"]} moving), #{got["refused"]} refused, #{got["draws"]} draws, #{got["ms"]} ms" if ENV["VERBOSE"]
    end
  end
end
