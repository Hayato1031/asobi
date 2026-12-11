# frozen_string_literal: true

require "test_helper"
require "json"

# Nothing jumps over ten minutes of the page's clock (DESIGN.md section 16,
# "② の確かめの細部"): the browser painter draws the Canvas reel Ruby builds
# of every kind of clock part in Node (test/web/clock-check.mjs) 1/60 second
# apart, at random steps, and from 10⁶ seconds on, and each frame is checked
# against the rules worked out again in that file (Ruby's rooms too), and
# watched for jumps. Skipped without node.
class ClockTest < Minitest::Test
  include AsobiTestHelper

  PAINT = File.expand_path("../lib/asobi/web/paint.js", __dir__)
  REEL_CHECK = File.expand_path("../lib/asobi/web/check.js", __dir__)
  CHECK = File.expand_path("web/clock-check.mjs", __dir__)

  def node
    found = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
    found || skip("node is not installed")
  end

  # Frame i of animate block k in a colour of its own (to see which is drawn).
  def tint(block, t, count)
    i = (t * count).round
    format("#%02x%02x%02x", i % 256, i / 256, 200 + block)
  end

  # Every kind of clock part, each in its own place: words in words, two
  # animate blocks (the second with a live part in its hole), one_by_one, a
  # trail, two value reactions and a click. Only circles and ellipses in
  # plain colours, which is what clock-check.mjs works out on its own.
  def picture
    dot = circle(3)
    star = circle(3).colored(:teal).move(right: 5).spin(every: 5).move(down: 10)
    [ellipse(16, 8).colored(:crimson).move(right: 20).pulse(every: 11, to: 1.5).spin(every: 7).move(right: 60, down: 60),
     dot.animate(7) { |d, t| d.colored(tint(0, t, 420)) }.move(right: 150, down: 60),
     star.animate(11) { |s, t| dot.colored(tint(1, t, 660)) + s }.move(right: 200, down: 60),
     circle(6).colored(:orange).repeat(5).in_row.bounce(every: 7).one_by_one.move(right: 250, down: 60),
     circle(6).colored(:purple).orbit(radius: 15, every: 11).trail(3).move(right: 60, down: 160),
     ellipse(16, 8).colored(:seagreen).move(right: 15).spin(every: 7).by(:mouse_x).move(right: 160, down: 160),
     ellipse(16, 8).colored(:seagreen).pulse(every: 11, to: 2).by(:mouse_y).move(right: 240, down: 160),
     circle(6).colored(:navy).pulse(every: 7, to: 1.8).when_clicked.move(right: 320, down: 160)].reduce(:+)
  end

  def test_ten_minutes_of_the_clock_draw_without_a_jump
    node_path = node
    reel = Asobi::Reel.of(picture, renderer: :canvas)
    assert_equal [420, 660], reel["frames"].map(&:size), "60 frames a second"
    json = Asobi::Reel.json(reel)
    %w[word frames hole later use react].each { |kind| assert_includes json, %(["#{kind}"), "a #{kind} node" }
    input = { reel:, width: 800, height: 600, clicks: { first: 1, every: 13 }, values: { mouse_x: 5, mouse_y: 3 } }
    out, err, status = capture3_utf8(node_path, CHECK, PAINT, REEL_CHECK, stdin_data: JSON.generate(input, max_nesting: false))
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
