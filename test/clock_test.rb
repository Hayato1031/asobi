# frozen_string_literal: true

require "test_helper"
require "json"

# Nothing jumps over ten minutes of the page's clock (DESIGN.md section 16,
# "② の確かめの細部"): the browser painter draws a reel of every kind of
# clock part in Node (test/web/clock-check.mjs) 1/60 second apart, at random
# steps, and from 10⁶ seconds on, and each frame is checked against the
# rules worked out again in that file, and watched for jumps. Skipped
# without node.
class ClockTest < Minitest::Test
  include AsobiTestHelper

  PAINT = File.expand_path("../lib/asobi/web/paint.js", __dir__)
  REEL_CHECK = File.expand_path("../lib/asobi/web/check.js", __dir__)
  CHECK = File.expand_path("web/clock-check.mjs", __dir__)

  def node
    found = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
    found || skip("node is not installed")
  end

  # Rooms (DESIGN.md section 16, "場所の出し方"), as [x0, y0, x1, y1].
  def union(a, b) = [[a[0], b[0]].min, [a[1], b[1]].min, [a[2], b[2]].max, [a[3], b[3]].max]
  def scaled(b, k) = b.map { _1 * k }
  def shifted(b, dx, dy) = [b[0] + dx, b[1] + dy, b[2] + dx, b[3] + dy]
  def around(b) = (r = [b[0], b[2]].product([b[1], b[3]]).map { |x, y| Math.hypot(x, y) }.max) && [-r, -r, r, r]
  def room(b) = [b[0], b[1], b[2] - b[0], b[3] - b[1]]

  # The reel: written by hand until canvas.rb writes moving pictures; then
  # Asobi::Reel.of(picture, renderer: :canvas) of the same picture, roughly
  #   [ellipse(8, 4).move(right: 20).pulse(every: 11, to: 1.5).spin(every: 7),
  #    dot.animate(7) { ... }, dot.animate(11) { |d, t| [d, star.spin(every: 5).move(down: 10)] },
  #    circle(6).repeat(5).in_row.bounce(every: 7).one_by_one, circle(6).orbit(radius: 15, every: 11).trail(3),
  #    ellipse(8, 4).move(right: 15).spin(every: 7).by(:mouse_x), ellipse(8, 4).pulse(every: 11, to: 2).by(:mouse_y),
  #    circle(6).pulse(every: 7, to: 1.8).when_clicked]
  # with each frame of the animate blocks in a colour of its own (to see which is drawn).
  def reel
    colors = [[0, 0, 128, 1], [220, 20, 60, 1], [0, 128, 128, 1], [255, 165, 0, 1], [128, 0, 128, 1], [46, 139, 87, 1]]
    looks = colors.each_index.map { { "fill" => _1 } }
    frame_look = lambda do |table, i|
      colors << [i % 256, i / 256, 200 + table, 1]
      looks << { "fill" => colors.size - 1 }
      looks.size - 1
    end
    ellipse = [-8, -4, 8, 4]
    dot = [-3, -3, 3, 3]
    six = [-6, -6, 6, 6]

    turned = shifted(ellipse, 20, 0)
    pulsed = union(turned, scaled(turned, 1.5))
    spun = around(pulsed)
    a = ["move", 60, 60, ["word", { "is" => "spin", "every" => 7 },
                          ["word", { "is" => "pulse", "every" => 11, "to" => 1.5 }, ["move", 20, 0, ["draw", 1, 1]], room(pulsed)], room(spun)]]

    star = around(shifted(dot, 5, 0))
    child = ["word", { "is" => "spin", "every" => 5 }, ["move", 5, 0, ["draw", 0, 2]], room(star)]
    frames = [Array.new(420) { |i| [["draw", 0, frame_look[0, i]]] },
              Array.new(660) { |i| [["group", [["draw", 0, frame_look[1, i]], ["move", 0, 10, ["hole"]]]]] }]
    b = [["move", 150, 60, ["frames", 0, 7, 0, room(dot)]],
         ["move", 200, 60, ["frames", 1, 11, 0, room(union(dot, shifted(star, 0, 10))), child]]]

    bounced = union(six, shifted(six, 0, -20))
    c = Array.new(5) do |i|
      word = { "is" => "bounce", "every" => 7, "height" => 20 }
      word["delay"] = i * 7 / 5.0 if i.positive?
      ["move", 250 + 15 * i, 60, ["word", word, ["draw", 2, 3], room(bounced)]]
    end

    shared = [["word", { "is" => "orbit", "every" => 11, "radius" => 15 }, ["draw", 2, 4], room([-21, -21, 21, 21])]]
    copies = [3, 2, 1].map { |k| ["later", k / 15.0, ["look", { "alpha" => 0.6 - 0.15 * k }, ["use", 0]]] }
    d = ["move", 60, 160, ["group", [*copies, ["use", 0]]]]

    value_spun = around(shifted(ellipse, 15, 0))
    e = [["move", 160, 160, ["react", { "turn" => "value", "from" => "mouse_x" },
                             ["word", { "is" => "spin", "every" => 7 }, ["move", 15, 0, ["draw", 1, 5]], room(value_spun)]]],
         ["move", 240, 160, ["react", { "turn" => "value", "from" => "mouse_y" },
                             ["word", { "is" => "pulse", "every" => 11, "to" => 2, "peak" => 5.5 }, ["draw", 1, 5], room(scaled(ellipse, 2))]]]]

    f = ["move", 320, 160, ["react", { "turn" => "click" },
                            ["word", { "is" => "pulse", "every" => 7, "to" => 1.8 }, ["draw", 2, 0], room(scaled(six, 1.8))]]]

    { "asobi" => "canvas", "v" => 1, "view" => [0, 0, 400, 300], "background" => [255, 255, 255, 1], "fps" => 60, "colors" => colors,
      "gradients" => [], "looks" => looks, "shapes" => [["circle", 3], ["ellipse", 8, 4], ["circle", 6]], "fonts" => [],
      "shared" => shared, "frames" => frames, "scene" => ["group", [a, *b, *c, d, *e, f]], "code" => nil, "error" => nil }
  end

  def test_ten_minutes_of_the_clock_draw_without_a_jump
    node_path = node
    input = { reel:, width: 800, height: 600, clicks: { first: 1, every: 13 }, values: { mouse_x: 5, mouse_y: 3 } }
    out, err, status = capture3_utf8(node_path, CHECK, PAINT, REEL_CHECK, stdin_data: JSON.generate(input))
    assert status.success?, err
    runs = JSON.parse(out)
    assert_equal ["1/60", "random", "from 10^6"], runs.map { _1["name"] }
    runs.each do |run|
      name = run["name"]
      assert_empty run["failures"], name
      assert_operator run["frames"], :>=, 600 * 30, name
      assert_equal 0, run["frameIndex"], "#{name}: each shape in the colour expected (each frames node's frame)"
      assert_operator run["matrix"], :<=, 1e-6, name
      assert_operator run["room"], :<=, 1e-3, name
      assert_operator run["ratio"], :<=, 1.01, "#{name}: shape #{run["worst"]} moves faster than in the first 11 seconds"
    end
    seconds = runs.sum { _1["seconds"] }
    assert_operator seconds, :<, 10, "three ways of ten minutes in under 10 seconds"
    if ENV["VERBOSE"]
      puts
      runs.each { |r| puts format("clock %-9s %6d frames, %2d shapes, matrices within %.1e, rooms %.1e, speed %.4f of the first 11 s, %.2f s", r["name"], r["frames"], r["shapes"], r["matrix"], r["room"], r["ratio"], r["seconds"]) }
    end
  end
end
