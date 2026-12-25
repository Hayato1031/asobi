# frozen_string_literal: true

require_relative "test_helper"
require "json"

# Sums in by and in the screen effects (0.5.0, DESIGN.md section 18):
# star.pulse.by(low * 0.5), show star, glitch: 1 - low. The browser gets no
# sums, so the reel writes what the sum makes of the value as a curve: numbers
# from 0 to 1, evenly apart, 2 for a straight line and 61 for any other. The
# browser reading along it is test/web/player-check.js's (site_test.rb), its
# check test/canvas_check_test.rb's.
class ValueCurveTest < Minitest::Test
  Clock = Asobi::Clock
  Value = Asobi::Value
  PLACES = Asobi::Sums::PLACES

  def low = by(:music, :low)

  # A straight line, kept from 0 to 1; none (nil) when the sum changes nothing.
  STRAIGHT = {
    ->(v) { v } => nil, ->(v) { v * 1 } => nil, ->(v) { v + 0 } => nil, ->(v) { v * 2 / 2 } => nil, ->(v) { v.clamp(0, 1) } => nil,
    ->(v) { v * 0.5 } => [0, 0.5], ->(v) { 1 - v } => [1, 0], ->(v) { v / 3 } => [0, 0.33333], ->(v) { 0.2 + v * 0.6 } => [0.2, 0.8],
    ->(v) { v * 0 } => [0, 0], ->(v) { v * 0 + 0.3 } => [0.3, 0.3], ->(v) { v + 2 } => [1, 1], ->(v) { v - 2 } => [0, 0]
  }.freeze
  # Any other line.
  BENT = [->(v) { v * 2 }, ->(v) { 1.5 - v }, ->(v) { v**2 }, ->(v) { v * v }, ->(v) { (v * 3).clamp(0.5, 0.8) }, ->(v) { 1 / (v + 1) },
          ->(v) { (v - 0.5).abs }, ->(v) { v * 0.1 - 0.05 }].freeze

  def test_the_curve_of_a_sum
    STRAIGHT.each do |sum, curve|
      value = sum.(low)
      curve.nil? ? assert_nil(value.curve, value.code) : assert_equal(curve, value.curve, value.code)
    end
    BENT.each do |sum|
      value = sum.(low)
      assert_equal 61, value.curve.size, value.code
      PLACES.zip(value.curve) { |v, n| assert_in_delta sum.(v).clamp(0, 1), n, 5e-6, "#{value.code} at #{v}" }
    end
  end

  # What the browser makes of it, between the 61 places too.
  def test_reading_along_a_curve
    assert_equal 0.3, Value.along(nil, 0.3)
    [0.0, 0.1, 0.5, 0.99, 1.0].each do |v|
      assert_in_delta v * 0.5, Value.along([0, 0.5], v), 1e-12
      assert_in_delta 1 - v, Value.along([1, 0], v), 1e-12
      assert_in_delta v <= 0.5 ? v * 2 : 1.5 - v, Value.along([0, 1, 0.5], v), 1e-12
      assert_in_delta v**2, Value.along((low**2).curve, v), 1e-4
    end
  end

  # The head of the react: the fields of the value as they were, its curve,
  # and a switch's toggle last. The motion below is the same.
  def test_by_writes_the_curve
    head = ->(value) { canvas(star.pulse(to: 3).by(value))["scene"] }
    {
      by(:mouse_x) => { "from" => "mouse_x" }, by(:mic, :low) => { "from" => "mic", "what" => "low" },
      by(:music, bands: 4)[1] => { "from" => "music", "band" => 1 }, by(:slider, :size) => { "slider" => "size" },
      on_beat => { "beat" => "mic" }, when_pressed("a") => { "key" => "a" }, by(:osc, "/bass") => { "osc" => "/bass" },
      by(:osc, "/note", in: 0..127) => { "osc" => "/note", "lo" => 0, "hi" => 127 }, on_osc("/kick") => { "osc" => "/kick", "hit" => true }
    }.each do |value, fields|
      react, was, word = head.(value)
      assert_equal [react, { "turn" => "value" }.merge(fields), word], [react, was, word], value.code
      _, now, same = head.(1 - value)
      assert_equal JSON.generate({ "turn" => "value" }.merge(fields, "curve" => [1, 0])), JSON.generate(now), value.code
      assert_equal word, same, value.code
    end
    assert_equal '{"turn":"value","key":"1","curve":[0,0.5],"toggle":true}', JSON.generate(head.(when_pressed("1", toggle: true) * 0.5)[1])
    assert_equal canvas(star.pulse.by(low)), canvas(star.pulse.by(low * 1)), "a sum that changes nothing"
    assert_equal "#<Asobi::Reaction value music low curve #{star.pulse.inspect}>", star.pulse.by(low * 0.5).inspect
  end

  # Motions of every kind followed along a curve: at v, the picture by(low)
  # alone has where the sum takes v.
  MOTIONS = {
    "a word" => ->(v) { star.pulse(to: 3).by(v) },
    "a loop" => ->(v) { star.move(right: 20).spin(every: 3).by(v) },
    "the last of two" => ->(v) { star.move(right: 9).spin.pulse(to: 2).by(v) },
    "a block" => ->(v) { star.animate(2) { |s, t| s.move(right: t * 50) }.by(v) },
    "in a row" => ->(v) { [star.fade(from: 0, to: 1).by(v), circle].to_art.in_row(gap: 4) },
    "a trail" => ->(v) { star.orbit(radius: 20).trail(3).by(v) },
    "a move after it" => ->(v) { star.sway.by(v).move(right: 30).rotate(20) },
    "with a value where numbers go" => ->(v) { circle(4 + low * 8).drift(right: 20).by(v) }
  }.freeze

  def test_the_picture_follows_the_sum
    MOTIONS.each do |name, make|
      plain = Clock.of(instance_exec(low, &make))
      { 1 - low => ->(v) { 1 - v }, low * 0.5 => ->(v) { v * 0.5 }, (low * 2).clamp(0.25, 0.75) => ->(v) { (v * 2).clamp(0.25, 0.75) } }.each do |sum, of|
        next if name == "with a value where numbers go" # the numbers follow low as it is

        scene = Clock.of(instance_exec(sum, &make))
        [0.0, 0.25, 0.5, 1.0].each { |v| assert_equal Clock.at(plain, 0.4, of.(v)).svg, Clock.at(scene, 0.4, v).svg, "#{name}, #{sum.code} at #{v}" }
      end
    end
    scene = Clock.of(instance_exec(1 - low, &MOTIONS["with a value where numbers go"]))
    assert_equal circle(4).drift(right: 20).by(low).then { Clock.at(Clock.of(_1), 0.0, 1.0) }.svg, Clock.at(scene, 0.0, 0.0).svg
    assert_equal circle(12).svg, Clock.at(scene, 0.0, 1.0).svg
  end

  # Before anything happens the value is at 0, and the motion where the sum
  # takes that: in an .svg, and with other motions going on around it.
  def test_at_rest
    far = star.move(right: 9).pulse(to: 3).at(0.5).svg
    assert_equal far, star.move(right: 9).pulse(to: 3).by(1 - low).rest.svg
    assert_equal star.pulse(to: 3).by(1 - low).to_svg, star.pulse(to: 3).by(1 - on_beat).to_svg
    assert_includes star.pulse(to: 3).by(1 - low).to_svg, "matrix(3 0 0 3 0 0)"
    assert_equal star.pulse(to: 3).by(low).to_svg, star.pulse(to: 3).by(low * 0.5).to_svg
    assert_equal star.svg, star.pulse(to: 3).by(low * 0.5).rest.svg

    both = star.spin(every: 4).pulse(every: 1, to: 3).by(1 - low) # the spin on the page's clock
    assert_kind_of Asobi::Motion, both
    [0, 1, 2.5].each { |t| assert_equal star.spin(every: 4).at(t).scale(3).svg, both.at(t).svg, "at #{t} s" }
    # a loop's end is its start: a turn waits a hair before it, all but round
    assert_in_delta 0, star.pulse.spin.by(1 - low).at(0).matrix.b, 1e-6
  end

  # --- the screen effects --------------------------------------------------------

  def test_the_effects_take_sums
    screen = ->(**effects) { canvas(star, **effects)["screen"] }
    assert_equal({ "glitch" => { "turn" => "value", "from" => "music", "what" => "low", "curve" => [0, 0.5] } }, screen.(glitch: low * 0.5))
    assert_equal({ "crt" => { "turn" => "value", "slider" => "tv", "curve" => [1, 0] } }, screen.(crt: 1 - by(:slider, :tv)))
    assert_equal({ "feedback" => { "turn" => "value", "beat" => "mic" } }, screen.(feedback: on_beat * 1))
    %i[feedback pixelated glitch chromatic crt].each do |name|
      made = screen.(name => (when_pressed("s", toggle: true) * 2))[name.to_s]
      assert_equal [%w[turn key curve toggle], 61, 1], [made.keys, made["curve"].size, made["curve"].last], name
    end
    reel = Asobi::Sketch.run("low = by(:music, :low)\nshow star, glitch: low * 0.5, crt: 0.3")
    assert_nil reel["error"]
    assert_equal [0, 0.5], reel["screen"]["glitch"]["curve"]
  end

  # --- what is no number from 0 to 1 -------------------------------------------------

  def test_a_colour_teaches
    rainbow = hsl(low * 360, 90, 60)
    e = assert_raises(ArgumentError) { star.pulse.by(rainbow) }
    assert_includes e.message, "You gave hsl(by(:music, :low) * 360, 90, 60)."
    e = assert_raises(ArgumentError) { canvas(star, glitch: rainbow) }
    assert_includes e.message, "glitch: can be true, a number from 0 to 1, or a value"
    assert_includes e.message, "You gave hsl(by(:music, :low) * 360, 90, 60)."
    in_language(:ja) do
      assert_raises(ArgumentError) { star.pulse.by(rainbow) }.then { assert_includes _1.message, "hsl(by(:music, :low) * 360, 90, 60)" }
    end
    reel = Asobi::Sketch.run("flower = star.pulse\nshow flower.by(hsl(by(:mic) * 360, 90, 60))", name: "rainbow.rb")
    assert_includes reel["error"], "rainbow.rb:2"
  end

  # The SVG reel plays a value of the mic, but no sum of it.
  def test_the_svg_renderer_has_no_curves
    assert Asobi::Reel.of(star.pulse.by(low), renderer: :svg)
    e = assert_raises(ArgumentError) { Asobi::Reel.of(star.pulse.by(low * 0.5), renderer: :svg) }
    assert_includes e.message, "play only on the Canvas renderer"
    e = assert_raises(ArgumentError) { Asobi::Reel.of(star.spin.pulse.by(low * 0.5), renderer: :svg) }
    assert_includes e.message, "renderer: :svg"
  end

  private

  def canvas(picture, **options) = Asobi::Reel.of(picture, renderer: :canvas, **options)
end
