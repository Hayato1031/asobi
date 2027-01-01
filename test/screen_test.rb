# frozen_string_literal: true

require_relative "test_helper"
require "json"
require "tmpdir"
require "asobi/live"

# Screen effects (0.4.0, DESIGN.md section 16: 画面効果 and ④ の細部): show
# and save("x.html") take crt:, chromatic:, glitch:, pixelated: and
# feedback:, the reel writes them in its "screen" field, and renderer: :svg
# and the .svg files have none. See lib/asobi/screen.rb. (The browser side
# is the browser tests'.)
class ScreenTest < Minitest::Test
  WEB = File.expand_path("../lib/asobi/web", __dir__)
  APPLIED = %w[feedback pixelated glitch chromatic crt].freeze
  EFFECTS = %i[crt chromatic glitch pixelated feedback].freeze

  def dot = Asobi.circle(radius: 5)

  def screen_of(art = dot, **options) = Asobi::Reel.of(art, **options)["screen"]

  def teach(error, key, **vars) = assert_equal(Asobi::Messages.text(key, **vars), error.message)

  # --- the table and the order -------------------------------------------------

  def test_the_effects_are_laid_on_in_a_fixed_order_and_true_has_one_number_each
    assert_equal %i[feedback pixelated glitch chromatic crt], Asobi::Screen::EFFECTS
    assert_equal({ crt: 0.5, chromatic: 0.5, glitch: 0.5, pixelated: 0.4, feedback: 0.5 }, Asobi::Screen::STRENGTH)
    assert_equal Asobi::Screen::EFFECTS.sort, Asobi::Screen::STRENGTH.keys.sort
    assert Asobi::Screen::EFFECTS.frozen?
    assert Asobi::Screen::STRENGTH.frozen?
  end

  # --- strengths ---------------------------------------------------------------

  def test_true_is_the_strength_of_the_table
    Asobi::Screen::STRENGTH.each do |name, number|
      assert_equal({ name.to_s => number }, screen_of(name => true), name.to_s)
    end
  end

  def test_a_number_from_0_to_1_goes_in_as_a_float
    EFFECTS.each do |name|
      [0, 1, 0.0, 1.0, 0.25, 0.123456, Rational(1, 2)].each do |given|
        got = screen_of(name => given)
        assert_equal [name.to_s], got.keys
        assert_instance_of Float, got[name.to_s], "#{name}: #{given.inspect}"
        assert_equal given.to_f, got[name.to_s]
      end
    end
    assert_equal '{"glitch":1.0,"crt":0.0}', JSON.generate(screen_of(crt: 0, glitch: 1))
  end

  def test_nil_and_false_are_no_effect_and_nothing_is_written
    refute Asobi::Reel.of(dot, crt: nil, chromatic: false, glitch: nil, pixelated: false, feedback: nil).key?("screen")
    assert_equal({ "glitch" => 0.5 }, screen_of(crt: nil, glitch: true, feedback: false))
    assert_equal Asobi::Reel.of(dot), Asobi::Reel.of(dot, crt: false, chromatic: nil)
    refute Asobi::Reel.of(dot).key?("screen")
    refute Asobi::Reel.of(dot.spin).key?("screen")
  end

  def test_a_value_is_the_head_of_the_react_node_by_writes
    pairs = [[Asobi.by(:slider, :size), { "turn" => "value", "slider" => "size" }],
             [Asobi.by(:mouse_x), { "turn" => "value", "from" => "mouse_x" }],
             [Asobi.by(:mouse_y), { "turn" => "value", "from" => "mouse_y" }],
             [Asobi.by(:mic), { "turn" => "value", "from" => "mic" }],
             [Asobi.by(:mic, :low), { "turn" => "value", "from" => "mic", "what" => "low" }],
             [Asobi.by(:music, :pitch), { "turn" => "value", "from" => "music", "what" => "pitch" }],
             [Asobi.on_beat, { "turn" => "value", "beat" => "mic" }],
             [Asobi.on_beat(:music), { "turn" => "value", "beat" => "music" }],
             [Asobi.when_pressed("c"), { "turn" => "value", "key" => "c" }],
             [Asobi.when_pressed("c", toggle: true), { "turn" => "value", "key" => "c", "toggle" => true }],
             [Asobi.by(:osc, "/bass"), { "turn" => "value", "osc" => "/bass" }],
             [Asobi.by(:osc, "/note", in: 0..127), { "turn" => "value", "osc" => "/note", "lo" => 0, "hi" => 127 }],
             [Asobi.by(:osc, "/x", in: 1.5..-0.5), { "turn" => "value", "osc" => "/x", "lo" => 1.5, "hi" => -0.5 }],
             [Asobi.on_osc("/kick"), { "turn" => "value", "osc" => "/kick", "hit" => true }]]
    pairs.each do |value, head|
      assert_equal({ "crt" => head }, screen_of(crt: value), value.inspect)
      # the same head as the react node of dot.pulse.by(value)
      react = Asobi::Reel.of(dot.pulse.by(value))["scene"]
      assert_equal head, find_react(react), value.inspect
      assert_equal JSON.generate(head), JSON.generate(find_react(react)), "same key order: #{value.inspect}"
    end
  end

  def find_react(node)
    return nil unless node.is_a?(Array)
    return node[1].slice(*Asobi::Canvas::REACT_FIELDS.map(&:to_s)) if node[0] == "react"

    node.each { |child| (found = find_react(child)) && (return found) }
    nil
  end

  def test_a_value_and_every_other_kind_of_strength_in_one_show
    knob = Asobi.by(:slider, :pixels)
    got = screen_of(crt: true, chromatic: 0.3, glitch: Asobi.on_beat, pixelated: knob, feedback: nil)
    assert_equal({ "pixelated" => { "turn" => "value", "slider" => "pixels" }, "glitch" => { "turn" => "value", "beat" => "mic" },
                   "chromatic" => 0.3, "crt" => 0.5 }, got)
  end

  # --- the field --------------------------------------------------------------

  def test_the_field_has_the_effects_in_the_order_they_are_laid_on
    written = { crt: true, feedback: 0.5, chromatic: 1, pixelated: 0.1, glitch: 0.2 }
    assert_equal APPLIED, screen_of(**written).keys
    assert_equal APPLIED, screen_of(**written.to_a.reverse.to_h).keys
    assert_equal %w[glitch crt], screen_of(crt: true, glitch: true).keys
    assert_equal '{"feedback":0.5,"pixelated":0.1,"glitch":0.2,"chromatic":1.0,"crt":0.5}',
                 JSON.generate(screen_of(**written))
  end

  def test_the_field_sits_between_grain_and_the_code_in_a_still_and_a_moving_reel
    [dot, dot.spin, dot.pulse.when_clicked].each do |thing|
      reel = Asobi::Reel.of(thing, grain: true, crt: true, code: "x")
      keys = reel.keys
      assert_equal "canvas", reel["asobi"]
      assert_equal keys.index("grain") + 1, keys.index("screen"), thing.inspect
      assert_equal keys.index("screen") + 1, keys.index("code"), thing.inspect
    end
  end

  def test_a_picture_without_effects_gives_the_same_reel_as_before
    [dot, dot.spin, dot.pulse.by(Asobi.by(:slider, :size)), dot.pulse.when_clicked].each do |thing|
      plain = Asobi::Reel.of(thing)
      assert_equal JSON.generate(plain), JSON.generate(Asobi::Reel.of(thing, crt: nil, chromatic: false))
    end
  end

  def test_the_preview_of_a_motion_has_the_field_too
    reel = Asobi::Reel.preview(dot.animate(1) { |c, t| c.scale(1 + t) }, crt: true, glitch: Asobi.on_beat)
    assert reel["pending"]
    assert_equal({ "glitch" => { "turn" => "value", "beat" => "mic" }, "crt" => 0.5 }, reel["screen"])
  end

  def test_steps_make_the_same_reel_as_of
    steps = Asobi::Reel.steps(dot.spin, crt: 0.5)
    reel = steps.step(0.01) until steps.done?
    assert_equal Asobi::Reel.of(dot.spin, crt: 0.5), reel
  end

  # --- values -----------------------------------------------------------------

  def test_sliders_and_toggles_only_the_effects_use_go_into_values
    got = Asobi::Reel.of(dot, crt: Asobi.by(:slider, :wobble), glitch: Asobi.when_pressed("g", toggle: true),
                              pixelated: Asobi.by(:slider, :pixels), feedback: Asobi.when_pressed("f", toggle: true))
    assert_equal({ "sliders" => %w[wobble pixels], "toggles" => %w[g f] }, got["values"], "toggles in the order written")
    assert_equal %w[sliders toggles], got["values"].keys
  end

  def test_a_key_that_is_no_switch_and_the_pointer_and_the_sound_add_nothing_to_values
    got = Asobi::Reel.of(dot, crt: Asobi.when_pressed("c"), glitch: Asobi.on_beat, chromatic: Asobi.by(:mouse_x),
                              feedback: Asobi.by(:mic, :low))
    refute got.key?("values")
  end

  def test_the_sliders_follow_the_order_they_were_made_and_the_toggles_the_pictures_first
    first = Asobi.by(:slider, :first)
    second = Asobi.by(:slider, :second)
    art = [dot.pulse.by(second), dot.spin.when_pressed("p", toggle: true), dot.fade(from: 0, to: 1).by(Asobi.when_pressed("q", toggle: true))]
    got = Asobi::Reel.of(art.to_art, crt: second, glitch: first, pixelated: Asobi.when_pressed("z", toggle: true),
                                     chromatic: Asobi.when_pressed("p", toggle: true))
    assert_equal %w[first second], got["values"]["sliders"], "made order, the picture's second and the effects' first"
    assert_equal %w[p q z], got["values"]["toggles"], "the picture's first, then the effects' (p once)"
    assert_equal({ "crt" => { "turn" => "value", "slider" => "second" }, "glitch" => { "turn" => "value", "slider" => "first" },
                   "chromatic" => { "turn" => "value", "key" => "p", "toggle" => true },
                   "pixelated" => { "turn" => "value", "key" => "z", "toggle" => true } }.sort_by { |k, _| APPLIED.index(k) }.to_h,
                 got["screen"])
  end

  def test_the_effects_toggles_follow_the_order_written_and_a_picture_keeps_the_bands
    got = Asobi::Reel.of(dot, crt: Asobi.when_pressed("1", toggle: true), feedback: Asobi.when_pressed("2", toggle: true))
    assert_equal %w[1 2], got["values"]["toggles"], "crt written first, though feedback is laid on first"
    got = Asobi::Reel.of(dot, feedback: Asobi.when_pressed("2", toggle: true), crt: Asobi.when_pressed("1", toggle: true))
    assert_equal %w[2 1], got["values"]["toggles"]
    banded = Asobi::Reel.of(dot.spin.by(:mic, :low), crt: Asobi.by(:slider, :x))["values"]
    assert_equal({ "sliders" => ["x"] }, banded)
  end

  def test_the_limits_of_sliders_and_toggles_count_the_effects_too
    sliders = Array.new(Asobi::Canvas::MAX_SLIDERS - 1) { |i| Asobi.by(:slider, "own #{i}") }
    art = sliders.map { dot.pulse.by(_1) }.to_art
    assert_equal 15, Asobi::Reel.of(art)["values"]["sliders"].size
    assert_equal 16, Asobi::Reel.of(art, crt: Asobi.by(:slider, :one))["values"]["sliders"].size
    assert_equal 15, Asobi::Reel.of(art, crt: sliders.first)["values"]["sliders"].size, "a slider the picture has counts once"
    error = assert_raises(ArgumentError) { Asobi::Reel.of(art, crt: Asobi.by(:slider, :one), glitch: Asobi.by(:slider, :two)) }
    teach error, :too_many_sliders, count: 17
    assert_includes error.message, "17 sliders"

    keys = (1..15).map { |i| dot.spin.when_pressed(i.to_s(16), toggle: true) }.to_art
    assert_equal 16, Asobi::Reel.of(keys, crt: Asobi.when_pressed("z", toggle: true))["values"]["toggles"].size
    error = assert_raises(ArgumentError) do
      Asobi::Reel.of(keys, crt: Asobi.when_pressed("y", toggle: true), glitch: Asobi.when_pressed("z", toggle: true))
    end
    teach error, :too_many_toggles, count: 17
    effects_only = EFFECTS.to_h { [_1, Asobi.when_pressed("k", toggle: true)] }
    assert_equal ["k"], Asobi::Reel.of(dot, **effects_only)["values"]["toggles"]
  end

  # --- teaching errors --------------------------------------------------------

  def test_a_number_outside_0_to_1_and_other_things_teach_in_both_languages
    EFFECTS.each do |name|
      [2, -0.1, 1.0001, "high", :high, Float::NAN, Float::INFINITY, Complex(1, 1), Object.new.freeze, dot].each do |given|
        error = assert_raises(ArgumentError, "#{name}: #{given.inspect}") { Asobi::Reel.of(dot, name => given) }
        assert_includes error.message, "#{name}: can be true, a number from 0 to 1, or a value"
        assert_includes error.message, "like show flower, #{name}: 0.5 or show flower, #{name}: by(:slider, :#{name}). You gave #{Asobi::Check.shown(given)}."
      end
    end
    in_language(:ja) do
      error = assert_raises(ArgumentError) { Asobi::Reel.of(dot, glitch: 3) }
      assert_equal "glitch: には true、0 から 1 までの数、値（つまみ・キー・拍など）のどれかを渡してください（いまは 3）。" \
                   "例：show flower, glitch: 0.5、show flower, glitch: by(:slider, :glitch)", error.message
    end
  end

  def test_bands_teach_in_both_languages
    bands = [Asobi.by(:music, :low), Asobi.by(:music, :high)]
    error = assert_raises(ArgumentError) { Asobi::Reel.of(dot, pixelated: bands) }
    assert_includes error.message, "pixelated: follows one value, not the bands of a sound"
    assert_includes error.message, "like show flower, pixelated: by(:music, :low)."
    in_language(:ja) do
      error = assert_raises(ArgumentError) { Asobi::Reel.of(dot, pixelated: bands) }
      assert_includes error.message, "pixelated: は音の帯ではなく、値を1つ渡してください"
      assert_includes error.message, "例：show flower, pixelated: by(:music, :low)"
    end
  end

  def test_the_svg_error_in_both_languages
    en = "Screen effects (crt:, chromatic:, glitch:, pixelated:, feedback:) play only on the Canvas renderer, " \
         "never in an .svg file. Leave out renderer: :svg, or the effect, like show flower, crt: true"
    ja = "画面効果（crt:・chromatic:・glitch:・pixelated:・feedback:）は Canvas でだけ効き、.svg には入りません。" \
         "renderer: :svg か効果を外してください。例：show flower, crt: true"
    assert_equal en, Asobi::Messages.text(:svg_screen)
    assert_equal ja, in_language(:ja) { Asobi::Messages.text(:svg_screen) }
    assert_equal en, assert_raises(ArgumentError) { Asobi::Reel.of(dot, renderer: :svg, crt: true) }.message
    in_language(:ja) { assert_equal ja, assert_raises(ArgumentError) { Asobi::Reel.of(dot, renderer: :svg, crt: true) }.message }
  end

  def test_the_svg_file_error_in_both_languages
    en = "Screen effects (crt:, chromatic:, glitch:, pixelated:, feedback:) never go into SVG. " \
         "Save an .html to keep them, or leave the effect out, like flower.save(\"flower.html\", crt: true)"
    ja = "画面効果（crt:・chromatic:・glitch:・pixelated:・feedback:）は SVG には入りません。" \
         "効果ごと残すなら .html で保存するか、効果を外してください。例：flower.save(\"flower.html\", crt: true)"
    assert_equal en, Asobi::Messages.text(:svg_file_screen)
    assert_equal ja, in_language(:ja) { Asobi::Messages.text(:svg_file_screen) }
    assert_equal en, assert_raises(ArgumentError) { dot.to_svg(crt: true) }.message
    in_language(:ja) { assert_equal ja, assert_raises(ArgumentError) { dot.to_svg(crt: true) }.message }
  end

  def test_an_unknown_keyword_is_rubys_own_complaint
    assert_equal "unknown keyword: :crtt", assert_raises(ArgumentError) { Asobi::Reel.of(dot, crtt: true) }.message
    assert_equal "unknown keywords: :a, :b", assert_raises(ArgumentError) { Asobi::Reel.of(dot, a: 1, b: 2) }.message
    assert_equal "unknown keyword: :nope", assert_raises(ArgumentError) { Asobi.show(dot, nope: 1) }.message
  end

  # --- SVG --------------------------------------------------------------------

  def svg_screen_message = Asobi::Messages.text(:svg_screen)

  def test_renderer_svg_with_an_effect_teaches_in_every_place
    message = svg_screen_message
    EFFECTS.each do |name|
      [dot, dot.spin, dot.pulse.when_clicked].each do |thing|
        assert_equal message, assert_raises(ArgumentError) { Asobi::Reel.of(thing, renderer: :svg, name => true) }.message
        assert_equal message, assert_raises(ArgumentError) { Asobi::Reel.steps(thing, renderer: :svg, name => 0.5) }.message
        assert_equal message, assert_raises(ArgumentError) { Asobi::Reel.html(thing, renderer: :svg, name => true) }.message
      end
      assert_equal message, assert_raises(ArgumentError) { Asobi::Reel.preview(dot.spin, renderer: :svg, name => Asobi.by(:slider, :a)) }.message
      assert_equal message, assert_raises(ArgumentError) { Asobi.show(dot, renderer: :svg, name => true) }.message
      assert_equal message, assert_raises(ArgumentError) { Asobi::Sketch.show(dot.spin, renderer: :svg, name => 0) }.message
    end
    with_renderer(:svg) do
      assert_equal message, assert_raises(ArgumentError) { Asobi::Reel.of(dot, crt: true) }.message, "the default renderer too"
      assert_equal message, assert_raises(ArgumentError) { Asobi::Sketch.show(dot, crt: true) }.message
    end
    Dir.mktmpdir do |dir|
      path = File.join(dir, "x.html")
      assert_equal message, assert_raises(ArgumentError) { dot.save(path, renderer: :svg, crt: true) }.message
      assert_equal message, assert_raises(ArgumentError) { dot.spin.save(path, renderer: :svg, glitch: true) }.message
      refute File.exist?(path)
    end
    in_language(:ja) do
      assert_includes assert_raises(ArgumentError) { Asobi::Reel.of(dot, renderer: :svg, crt: true) }.message, "画面効果"
      error = assert_raises(ArgumentError) { Asobi.show(dot, renderer: :svg, crt: true) }
      assert_includes error.message, "例：show flower, crt: true"
    end
  end

  def test_an_svg_file_and_to_svg_with_an_effect_teach_and_false_and_nil_pass
    message = Asobi::Messages.text(:svg_file_screen)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "x.svg")
      EFFECTS.each do |name|
        assert_equal message, assert_raises(ArgumentError) { dot.save(path, name => true) }.message
        assert_equal message, assert_raises(ArgumentError) { dot.save(path, name => 0.2) }.message
        assert_equal message, assert_raises(ArgumentError) { dot.to_svg(name => Asobi.by(:slider, :s)) }.message
        assert_equal message, assert_raises(ArgumentError) { dot.to_svg(on: :black, name => true) }.message
      end
      refute File.exist?(path)
      assert_equal message, assert_raises(ArgumentError) { dot.save(path, grain: true, crt: false, glitch: true) }.message
      dot.save(path, crt: false, chromatic: nil, glitch: false)
      assert_equal dot.to_svg, File.read(path, encoding: "UTF-8")
    end
    assert_equal dot.to_svg, dot.to_svg(crt: nil, feedback: false)
    assert_equal dot.to_svg(on: :black, grain: 0.2), dot.to_svg(on: :black, grain: 0.2, glitch: false)
    assert_raises(ArgumentError) { dot.to_svg(nope: 1) }
  end

  def test_the_svg_error_comes_before_svg_values_and_the_clock_error
    size = Asobi.by(:slider, :size)
    values_picture = Asobi.star(radius: 10).pulse(to: 3).by(size)
    clock_picture = Asobi.star(radius: 10).spin.pulse.when_clicked
    assert_equal Asobi::Messages.text(:svg_values), assert_raises(ArgumentError) { Asobi::Reel.of(values_picture, renderer: :svg) }.message
    assert_equal Asobi::Messages.text(:svg_reaction_clock), assert_raises(ArgumentError) { Asobi::Reel.of(clock_picture, renderer: :svg) }.message
    [values_picture, clock_picture, [values_picture, clock_picture].to_art].each do |thing|
      assert_equal svg_screen_message, assert_raises(ArgumentError) { Asobi::Reel.of(thing, renderer: :svg, crt: true) }.message
      assert_equal svg_screen_message, assert_raises(ArgumentError) { Asobi::Reel.steps(thing, renderer: :svg, crt: true) }.message
      assert_equal svg_screen_message, assert_raises(ArgumentError) { Asobi::Reel.preview(thing, renderer: :svg, crt: true) }.message if Asobi::Reel.motion?(thing)
      assert_equal svg_screen_message, assert_raises(ArgumentError) { Asobi::Reel.html(thing, renderer: :svg, crt: true) }.message
    end
    # off, the old errors are as before
    assert_equal Asobi::Messages.text(:svg_values), assert_raises(ArgumentError) { Asobi::Reel.of(values_picture, renderer: :svg, crt: false) }.message
    message = Asobi::Sketch.run("show circle.pulse.by(by(:slider, :a)), renderer: :svg, crt: true\n", name: "s.rb")["error"]
    assert_includes message, svg_screen_message
    refute_includes message, Asobi::Messages.text(:svg_values)
  ensure
    Asobi::Sketch.forget
  end

  def test_an_svg_reel_with_effects_off_is_as_before
    assert_equal Asobi::Reel.of(dot, renderer: :svg), Asobi::Reel.of(dot, renderer: :svg, crt: nil, glitch: false)
    refute Asobi::Reel.of(dot, renderer: :svg).key?("screen")
  end

  # --- show and the sketch ----------------------------------------------------

  def test_show_remembers_the_effects_in_the_order_written
    knob = Asobi.by(:slider, :size)
    Asobi.show(dot, on: :black, crt: true, glitch: knob, chromatic: nil, pixelated: 0)
    shown = Asobi::Sketch.shown
    assert_equal({ crt: true, glitch: knob, pixelated: 0 }, shown.screen)
    assert_equal %i[crt glitch pixelated], shown.screen.keys
    assert_equal %i[on paper grain controls renderer crt glitch pixelated], shown.options.keys
    reel = Asobi::Reel.of(shown.thing, **shown.options)
    assert_equal %w[pixelated glitch crt], reel["screen"].keys
    Asobi::Sketch.show(dot)
    assert_equal({}, Asobi::Sketch.shown.screen)
    Asobi::Sketch.forget
    assert_nil Asobi::Sketch.shown
  end

  def test_show_fails_on_its_own_line_and_a_sketch_run_says_so
    error = Asobi::Sketch.run("show circle\nshow circle, crt: 5\n", name: "s.rb")["error"]
    assert_includes error, "crt: can be true"
    assert_includes error, "s.rb:2"
    assert_equal "unknown keyword: :crt2", assert_raises(ArgumentError) { Asobi.show(dot, crt2: true) }.message
    in_language(:ja) do
      assert_includes Asobi::Sketch.run("show circle, feedback: 2\n", name: "s.rb")["error"], "feedback: には"
    end
  ensure
    Asobi::Sketch.forget
  end

  def test_a_sketch_makes_the_reel_the_live_view_sends
    reel = Asobi::Sketch.run("knob = by(:slider, :pixels)\nshow circle.spin, crt: true, pixelated: knob\n", name: "s.rb")
    assert_equal({ "pixelated" => { "turn" => "value", "slider" => "pixels" }, "crt" => 0.5 }, reel["screen"])
    assert_equal({ "sliders" => ["pixels"] }, reel["values"])
    plain = Asobi::Sketch.run("show circle.spin\n", name: "s.rb")
    refute plain.key?("screen")
  ensure
    Asobi::Sketch.forget
  end

  def test_the_top_level_word_takes_them_too
    show dot, crt: true
    assert_equal({ crt: true }, Asobi::Sketch.shown.screen)
  end

  # --- the page ---------------------------------------------------------------

  def screen_js = File.read(File.join(WEB, "screen.js"), encoding: "UTF-8")

  def test_a_saved_page_has_screen_js_only_when_the_reel_has_a_screen
    Dir.mktmpdir do |dir|
      path = File.join(dir, "x.html")
      [dot, dot.spin, dot.pulse.when_clicked].each do |thing|
        thing.save(path, crt: true)
        page = File.read(path, encoding: "UTF-8")
        reel = Asobi::Reel.of(thing, crt: true)
        assert_includes page, "<script>#{screen_js}</script>\n", thing.inspect
        assert_equal 5, page.scan("<script>").size, "the player, the check, the painter, the effects, the mount"
        assert_operator page.index(File.read(File.join(WEB, "paint.js"), encoding: "UTF-8")), :<, page.index(screen_js)
        assert_operator page.index(screen_js), :<, page.rindex("AsobiPlayer.mount(")
        assert_includes page, "update(#{Asobi::Reel.script_json(reel)});"
        assert_equal page.scan("<script").size, page.scan(%r{</script}i).size, "no other end of a script"

        thing.save(path)
        refute_includes File.read(path, encoding: "UTF-8"), screen_js, "no effects: no screen.js"
        thing.save(path, crt: false, glitch: nil)
        refute_includes File.read(path, encoding: "UTF-8"), screen_js
        assert_equal 4, File.read(path, encoding: "UTF-8").scan("<script>").size
      end
    end
  end

  def test_the_html_of_a_reel_made_before_has_screen_js_when_its_field_is
    reel = Asobi::Reel.of(dot, glitch: 0.5)
    assert_includes Asobi::Reel.html(reel), "<script>#{screen_js}</script>"
    refute_includes Asobi::Reel.html(Asobi::Reel.of(dot)), "<script>#{screen_js}"
    assert_equal Asobi::Reel.html(dot, crt: 0.5), Asobi::Reel.html(Asobi::Reel.of(dot, crt: 0.5))
  end

  def test_screen_js_is_the_file_in_the_web_folder_and_safe_between_script_tags
    assert_equal File.join(WEB, "screen.js"), Asobi::Reel::SCREEN
    refute_match(/<!--|<script/i, screen_js)
  end

  def test_the_live_display_serves_screen_js_from_its_fixed_list
    address, (path, type) = Asobi::Live::WEB_FILES.find { |key, _| key == "/web/screen.js" }
    assert_equal "/web/screen.js", address
    assert_equal File.join(WEB, "screen.js"), path
    assert_equal "text/javascript; charset=utf-8", type
  end

  def test_asobi_pure_has_the_effects_too
    out, err, status = capture3_utf8(RbConfig.ruby, "-I", File.expand_path("../lib", __dir__), "-e",
                                     'require "asobi/pure"; r = Asobi::Reel.of(Asobi.circle(5), crt: true); puts r["screen"]')
    assert status.success?, err
    assert_includes out, "crt"
  end

  # --- the bands of a sound in a screen effect (stage 5) -----------------------------

  def test_a_band_of_a_sound_in_an_effect_declares_the_bands
    bands = Asobi.by(:music, bands: 32)
    got = Asobi::Reel.of(dot, glitch: bands.first)
    assert_equal({ "bands" => 32 }, got["values"])
    assert_equal({ "glitch" => { "turn" => "value", "from" => "music", "band" => 0 } }, got["screen"])
    both = Asobi::Reel.of(dot, crt: bands[31], glitch: bands.first)
    assert_equal({ "bands" => 32 }, both["values"])
    assert_equal({ "turn" => "value", "from" => "music", "band" => 31 }, both["screen"]["crt"])
  end

  def test_a_picture_and_its_effects_share_one_number_of_bands
    bands = Asobi.by(:music, bands: 8)
    bar = dot.pulse(to: 2).by(bands[2])
    got = Asobi::Reel.of(bar, crt: bands.last, glitch: Asobi.by(:mic, bands: 8).first)
    assert_equal({ "bands" => 8 }, got["values"], "the same number in the picture and in the effects")
    assert_equal({ "bands" => 8 }, Asobi::Reel.of(dot.pulse.by(:mic, :low), crt: bands.last)["values"], "the picture's own bands are kept")
    {
      "picture and effect" => -> { Asobi::Reel.of(bar, crt: Asobi.by(:music, bands: 32).first) },
      "two effects" => -> { Asobi::Reel.of(dot, crt: bands.first, glitch: Asobi.by(:mic, bands: 16).first) }
    }.each do |name, write|
      e = assert_raises(ArgumentError, name, &write)
      assert_includes e.message, "one picture uses one number of bands. Make the bands once and use them again, like bands = by(:music, bands: 32)"
    end
    e = assert_raises(ArgumentError) { Asobi::Reel.of(bar, crt: Asobi.by(:music, bands: 32).first) }
    assert_includes e.message, "This picture listens in 8 bands and in 32 bands"
    in_language(:ja) do
      e = assert_raises(ArgumentError) { Asobi::Reel.of(bar, crt: Asobi.by(:music, bands: 32).first) }
      assert_includes e.message, "この絵は 8 本の帯と 32 本の帯を使っています。"
    end
  end

  def test_a_whole_list_of_bands_is_still_the_screen_bands_error
    error = assert_raises(ArgumentError) { Asobi::Reel.of(dot, crt: Asobi.by(:music, bands: 4)) }
    assert_includes error.message, "crt: follows one value, not the bands of a sound"
  end

  def test_bands_in_an_effect_are_canvas_only_like_every_effect
    band = Asobi.by(:music, bands: 4).first
    assert_equal svg_screen_message, assert_raises(ArgumentError) { Asobi::Reel.of(dot, renderer: :svg, crt: band) }.message
    assert_equal svg_screen_message, assert_raises(ArgumentError) { Asobi::Reel.of(dot, renderer: :svg, crt: true) }.message
  end

  # --- OSC in a screen effect (0.4.1, DESIGN.md section 17) -------------------------

  # The design's own line: show circle.pulse.by(:osc, "/bass"), glitch: on_osc("/kick").
  def test_an_osc_value_in_an_effect_declares_its_address_after_the_pictures
    got = Asobi::Sketch.run(%(show circle.pulse.by(:osc, "/bass"), glitch: on_osc("/kick")\n), name: "osc.rb")
    assert_nil got["error"]
    assert_equal({ "osc" => %w[/bass /kick] }, got["values"])
    assert_equal({ "glitch" => { "turn" => "value", "osc" => "/kick", "hit" => true } }, got["screen"])
    assert_includes Asobi::Reel.json(got), '"values":{"osc":["/bass","/kick"]}'
    assert_includes Asobi::Reel.json(got), '"screen":{"glitch":{"turn":"value","osc":"/kick","hit":true}}'

    only = Asobi::Reel.of(dot, crt: Asobi.by(:osc, "/crt"), feedback: Asobi.on_osc("/fb"), glitch: Asobi.on_osc("/crt"))
    assert_equal({ "osc" => %w[/crt /fb] }, only["values"], "in the order written, each address once")
    mixed = Asobi::Reel.of(dot.spin.when_pressed("1", toggle: true), crt: Asobi.by(:slider, :wobble), glitch: Asobi.on_osc("/g"),
                           pixelated: Asobi.by(:music, bands: 4).first)
    assert_equal({ "sliders" => ["wobble"], "toggles" => ["1"], "bands" => 4, "osc" => ["/g"] }, mixed["values"])
    kept = Asobi::Reel.of(dot.flash.on_osc("/a"), crt: Asobi.by(:osc, "/a", in: 0..9), glitch: 0.5)
    assert_equal({ "osc" => ["/a"] }, kept["values"], "an address the picture has counts once")
  ensure
    Asobi::Sketch.forget
  end

  def test_the_limit_of_osc_addresses_counts_the_effects_too
    own = Array.new(Asobi::Canvas::MAX_OSC - 1) { |i| dot.pulse.by(Asobi.by(:osc, "/own#{i}")) }.to_art
    assert_equal 15, Asobi::Reel.of(own)["values"]["osc"].size
    assert_equal 16, Asobi::Reel.of(own, crt: Asobi.on_osc("/one"))["values"]["osc"].size
    assert_equal 15, Asobi::Reel.of(own, crt: Asobi.by(:osc, "/own0", in: 0..1))["values"]["osc"].size
    error = assert_raises(ArgumentError) { Asobi::Reel.of(own, crt: Asobi.on_osc("/one"), glitch: Asobi.by(:osc, "/two")) }
    teach error, :too_many_osc, count: 17
    effects_only = EFFECTS.to_h { [_1, Asobi.on_osc("/k")] }
    assert_equal ["/k"], Asobi::Reel.of(dot, **effects_only)["values"]["osc"]
    in_language(:ja) do
      error = assert_raises(ArgumentError) { Asobi::Reel.of(own, crt: Asobi.on_osc("/one"), glitch: Asobi.by(:osc, "/two")) }
      assert_includes error.message, "この絵が聞く OSC のアドレスは 17 個で"
    end
  end

  def test_osc_in_an_effect_is_canvas_only_like_every_effect
    [Asobi.by(:osc, "/a"), Asobi.on_osc("/a"), Asobi.by(:osc, "/a", in: 0..127)].each do |value|
      assert_equal svg_screen_message, assert_raises(ArgumentError) { Asobi::Reel.of(dot, renderer: :svg, glitch: value) }.message
    end
  end
end
