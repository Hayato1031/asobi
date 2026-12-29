# frozen_string_literal: true

require "test_helper"
require "json"

# Nothing jumps over ten minutes of the page's clock (DESIGN.md section 16,
# "② の確かめの細部"): the browser painter draws the Canvas reel Ruby builds
# of every kind of clock part in Node (test/web/clock-check.mjs) 1/60 second
# apart, at random steps, and from 10⁶ seconds on, and each frame is checked
# against the rules worked out again in that file (Ruby's rooms too), and
# watched for jumps. So do stage 3's toggles, switched on and off every 3.3
# seconds by the player's rules ("確かめ方" of ③). Skipped without node.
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
  # trail, two value reactions and a click; and toggles (stage 3), each over
  # parts of two loops, so that switched off, one part rests at the end of
  # its own loop while the other goes on to the end of its (the halt): words
  # in words and a word on a key's switch, a trail and a word on a click's,
  # a third animate block and a word on the key's switch, and the value of
  # the key's switch. Only circles and ellipses in plain colours, which is
  # what clock-check.mjs works out on its own.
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
     circle(6).colored(:navy).pulse(every: 7, to: 1.8).when_clicked.move(right: 320, down: 160),
     (ellipse(16, 8).colored(:gold).move(right: 20).pulse(every: 11, to: 1.5).spin(every: 7) +
      circle(5).colored(:gold).pulse(every: 11, to: 1.6).move(down: 30)).when_pressed("1", toggle: true).move(right: 60, down: 260),
     (circle(6).colored(:olive).orbit(radius: 15, every: 11).trail(3) +
      ellipse(8, 4).colored(:olive).move(right: 10).spin(every: 5).move(down: 30)).when_clicked(toggle: true).move(right: 160, down: 260),
     ellipse(16, 8).colored(:teal).pulse(every: 11, to: 2).by(Asobi.when_pressed("1", toggle: true)).move(right: 240, down: 260),
     (dot.animate(7) { |d, t| d.colored(tint(2, t, 420)) } +
      ellipse(8, 4).colored(:maroon).move(right: 8).spin(every: 3).move(down: 30)).when_pressed("1", toggle: true).move(right: 320, down: 260)]
      .reduce(:+)
  end

  # Stage 5's words (DESIGN.md section 16, "⑤ の細部"), in the same plain
  # shapes: a ring of 12 that pulse with a bounce, turning with a snap, as a
  # whole and picked (take, select), a sway with each ease (its delay puts
  # it upright at 0 seconds), bars that grow upwards from their own feet,
  # an ease on a key's switch and on a value. clock-check.mjs has the ease
  # formulas written again of its own.
  def eased_picture
    ring = ellipse(8, 5).colored(:gold).pulse(to: 1.6, beats: 1, ease: :bounce).repeat(12).in_ring(radius: 70)
             .spin(beats: 8, ease: :snap)
    sways = %i[snap bounce linear].map.with_index do |ease, i|
      ellipse(5, 18).colored(:crimson).move(down: 18).sway(by: 30, every: 3 + i, ease:).move(right: 30 * i)
    end.reduce(:+)
    bars = ellipse(3, 10).colored(:navy).repeat(5).in_row(gap: 4).pulse(height: 3, from: :bottom, ease: :linear).one_by_one
    [ring.move(right: 90, down: 90), ring.take(6).move(right: 300, down: 90),
     ring.select.with_index { |_, i| i.odd? }.move(right: 500, down: 90),
     sways.move(right: 60, down: 220), bars.move(right: 250, down: 240),
     ellipse(16, 8).colored(:teal).pulse(to: 2, height: 3, every: 5, ease: :snap).when_pressed("1", toggle: true).move(right: 400, down: 240),
     ellipse(16, 8).colored(:seagreen).move(right: 15).spin(every: 7, ease: :bounce).by(:mouse_x).move(right: 500, down: 240)].reduce(:+)
  end

  def test_ten_minutes_of_eased_words_draw_without_a_jump
    node_path = node
    reel = Asobi::Reel.of(eased_picture, renderer: :canvas)
    json = Asobi::Reel.json(reel)
    %w[snap bounce linear].each { assert_includes json, %("ease":"#{_1}"), "an ease #{_1}" }
    assert_includes json, '"height":3', "a pulse's height"
    input = { reel:, width: 800, height: 600, clicks: { first: 1, every: 13 }, values: { mouse_x: 5, mouse_y: 3 },
              toggles: { first: 1.5, every: 3.3 } }
    out, err, status = capture3_utf8(node_path, CHECK, PAINT, REEL_CHECK, stdin_data: JSON.generate(input, max_nesting: false))
    assert status.success?, err
    runs = JSON.parse(out)
    assert_equal ["1/60", "random", "from 10^6"], runs.map { _1["name"] }
    runs.each do |run|
      assert_empty run["failures"], run["name"]
      assert_operator run["frames"], :>=, 600 * 30, run["name"]
      assert_operator run["matrix"], :<=, 1e-6, "#{run["name"]}: matrices as the formulas written again in clock-check.mjs"
      assert_operator run["room"], :<=, 1e-3, "#{run["name"]}: each shape inside its rooms"
      # 1.01 for the words of 0.3; a snap or a bounce is quick for a short while, and at random steps the first
      # 11 seconds don't see its quickest (a jump is far more than a tenth)
      assert_operator run["ratio"], :<=, 1.1, "#{run["name"]}: shape #{run["worst"]} moves faster than in the first 11 seconds"
      assert_operator run["toggles"]["on"], :>, 1000, run["name"]
    end
    puts "\neased clock: #{runs.map { format("%s %.1e %.2fs", _1["name"], _1["matrix"], _1["seconds"]) }.join(", ")}" if ENV["VERBOSE"]
  end

  # Parts in beats, in seconds, and both on one reaction (DESIGN.md section
  # 19): each in its own time, on the page's clock and on that of a beat from
  # outside that goes another way.
  def beats_picture
    dot = circle(3)
    both = ->(color) { ellipse(16, 8).colored(color).move(right: 20).pulse(beats: 3, to: 1.5) + circle(5).colored(color).pulse(every: 2, to: 1.6).move(down: 30) }
    [ellipse(16, 8).colored(:crimson).move(right: 20).pulse(beats: 11, to: 1.5).spin(every: 7).move(right: 60, down: 60),
     dot.animate(beats(14)) { |d, t| d.colored(tint(0, t, 420)) }.move(right: 150, down: 60),
     circle(6).colored(:orange).repeat(5).in_row.bounce(beats: 7).one_by_one.move(right: 250, down: 60),
     circle(6).colored(:purple).orbit(radius: 15, beats: 11).trail(3).move(right: 60, down: 160),
     ellipse(16, 8).colored(:seagreen).move(right: 15).spin(beats: 7).by(:mouse_x).move(right: 160, down: 160),
     both.(:navy).when_clicked.move(right: 320, down: 160),
     both.(:gold).when_pressed("1", toggle: true).move(right: 60, down: 260),
     (circle(6).colored(:olive).orbit(radius: 15, beats: 11).trail(3) +
      ellipse(8, 4).colored(:olive).move(right: 10).spin(every: 5).move(down: 30)).when_clicked(toggle: true).move(right: 160, down: 260),
     (dot.animate(7) { |d, t| d.colored(tint(2, t, 420)) } +
      ellipse(8, 4).colored(:maroon).move(right: 8).spin(beats: 3).move(down: 30)).when_pressed("1", toggle: true).move(right: 320, down: 260)]
      .reduce(:+)
  end

  def test_ten_minutes_of_parts_in_beats_and_in_seconds_draw_without_a_jump
    node_path = node
    reel = Asobi::Reel.of(beats_picture, renderer: :canvas)
    assert_equal({ "bpm" => 120 }, reel["tempo"])
    input = { reel:, whole: WholeReel.of(reel), width: 800, height: 600, clicks: { first: 1, every: 13 }, values: { mouse_x: 5 },
              toggles: { first: 1.5, every: 3.3 }, beat: true }
    out, err, status = capture3_utf8(node_path, CHECK, PAINT, REEL_CHECK, stdin_data: JSON.generate(input, max_nesting: false))
    assert status.success?, err
    runs = JSON.parse(out)
    assert_equal ["1/60", "random", "from 10^6", "by a beat"], runs.map { _1["name"] }
    runs.each do |run|
      name = run["name"]
      assert_empty run["failures"], name
      assert_equal 0, run["frameIndex"], "#{name}: each shape in the colour expected (each frames node's frame)"
      assert_operator run["matrix"], :<=, 1e-6, name
      assert_operator run["room"], :<=, 1e-3, name
      assert_operator run["ratio"], :<=, 1.1, "#{name}: shape #{run["worst"]} moves faster than in the first 11 seconds"
      assert_operator run["toggles"]["finishing"], :>, 1000, name
      assert_operator run["toggles"]["again"], :>, 50, "#{name}: pressed again while finishing their loops"
    end
    puts "\nclock in beats: #{runs.map { format("%s %.1e %.2fs", _1["name"], _1["matrix"], _1["seconds"]) }.join(", ")}" if ENV["VERBOSE"]
  end

  def test_ten_minutes_of_the_clock_draw_without_a_jump
    node_path = node
    reel = Asobi::Reel.of(picture, renderer: :canvas)
    assert_equal [420, 660, 420], frame_counts(reel), "60 frames a second"
    assert_equal({ "toggles" => ["1"] }, reel["values"])
    json = Asobi::Reel.json(reel)
    %w[word frames hole later use react].each { |kind| assert_includes json, %(["#{kind}"), "a #{kind} node" }
    assert_includes json, '"tracks":["', "frames parts as items, their numbers in tracks"
    input = { reel:, whole: WholeReel.of(reel), width: 800, height: 600, clicks: { first: 1, every: 13 }, values: { mouse_x: 5, mouse_y: 3 },
              toggles: { first: 1.5, every: 3.3 } }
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
      toggles = run["toggles"]
      assert_equal 182, toggles["presses"], "#{name}: every 3.3 seconds"
      assert_operator toggles["again"], :>, 50, "#{name}: pressed again while finishing their loops"
      %w[on finishing resting swinging].each { assert_operator toggles[_1], :>, 1000, "#{name}: #{_1}" }
    end
    # The budget is for each shape in each frame: 10 seconds were set for the 16 shapes before stage 3's toggles
    # (104,109 frames in the three ways), 6 microseconds each. Its toggles made 26 shapes; each costs as before.
    per_shape = runs.sum { _1["seconds"] } / runs.sum { _1["frames"] * _1["shapes"] }
    assert_operator per_shape, :<, 6e-6, "three ways of ten minutes: each shape in each frame in under 6 microseconds"
    if ENV["VERBOSE"]
      puts
      runs.each { |r| puts format("clock %-9s %6d frames, %2d shapes, matrices within %.1e, rooms %.1e, speed %.4f of the first 11 s, %.2f s", r["name"], r["frames"], r["shapes"], r["matrix"], r["room"], r["ratio"], r["seconds"]) }
      runs.each { |r| puts format("toggles %-9s %s", r["name"], r["toggles"].map { |k, v| "#{k} #{v}" }.join(", ")) }
    end
  end
end
