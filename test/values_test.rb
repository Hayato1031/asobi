# frozen_string_literal: true

require_relative "test_helper"

# Values (0.4.0, DESIGN.md section 16: 値, トグル, 上限 and D15): by,
# on_beat and when_pressed without a receiver make a value, and a motion
# follows it with by (flower.pulse(to: 3).by(knob)). See
# lib/asobi/values.rb and lib/asobi/reaction.rb. (The values in a reel are
# test/canvas_test.rb's.)
class ValuesTest < Minitest::Test
  def dot = Asobi.circle(radius: 5)

  # A class that includes Asobi::Art with this to_art (the block runs on
  # the picture, as a def would).
  def picture_class(&to_art)
    Class.new do
      include Asobi::Art
      define_method(:to_art, &to_art)
    end
  end

  # --- what a value is ---------------------------------------------------------

  def test_each_writing_is_a_small_frozen_value
    [
      [-> { by(:slider, :size) }, "slider", ["size"], 'slider "size"'],
      [-> { by(:slider, "trail length") }, "slider", ["trail length"], 'slider "trail length"'],
      [-> { by(:mouse_x) }, "mouse_x", [], "mouse_x"],
      [-> { by(:mouse_y) }, "mouse_y", [], "mouse_y"],
      [-> { by(:mic) }, "mic", [], "mic"],
      [-> { by(:mic, :low) }, "mic", ["low"], "mic low"],
      [-> { by(:music, :pitch) }, "music", ["pitch"], "music pitch"],
      [-> { on_beat }, "beat", ["mic"], "beat mic"],
      [-> { on_beat(:music) }, "beat", ["music"], "beat music"],
      [-> { when_pressed("1") }, "key", ["1"], 'key "1"'],
      [-> { when_pressed(:space) }, "key", [" "], 'key " "'],
      [-> { when_pressed("1", toggle: true) }, "toggle", ["1"], 'toggle "1"']
    ].each do |make, source, args, shown|
      value = make.call
      assert_instance_of Asobi::Value, value
      assert_equal [source, args], [value.source, value.args], shown
      assert value.frozen?, shown
      assert value.args.frozen?, shown
      assert_equal "#<asobi value: #{shown}>", value.inspect
      assert_equal value.inspect, value.to_s
      assert_equal make.call, value, "#{shown}: the same writing is the same value"
      assert_equal make.call.hash, value.hash, shown
      refute_kind_of Asobi::Art, value, "a value is no picture"
      refute_kind_of Numeric, value, "a value is no number"
    end
  end

  def test_the_same_writing_is_the_same_value_and_others_are_not
    assert_equal by(:slider, :size), by(:slider, "size"), ":size and \"size\" are one slider"
    refute_equal by(:slider, :size), by(:slider, :Size), "big and small letters differ"
    assert_equal by(:mic), by(:mic, :volume), "the volume is how loud: the same as no part"
    assert_equal by(:mouse_x), by("mouse_x")
    refute_equal by(:mic), by(:music)
    refute_equal by(:mic, :low), by(:mic, :high)
    assert_equal on_beat, on_beat(:mic)
    refute_equal on_beat, on_beat(:music)
    assert_equal when_pressed(" "), when_pressed(:space)
    assert_equal when_pressed("1"), when_pressed("1", toggle: false)
    refute_equal when_pressed("1"), when_pressed("1", toggle: true)
    refute_equal when_pressed("1"), when_pressed("2")
    assert_equal 1, [by(:slider, :size), by(:slider, "size"), Asobi.by(:slider, :size)].uniq.size
  end

  def test_a_value_shows_how_it_is_written
    {
      by(:slider, :size) => "by(:slider, :size)",
      by(:slider, "trail length") => 'by(:slider, :"trail length")',
      by(:mouse_x) => "by(:mouse_x)",
      by(:mic, :low) => "by(:mic, :low)",
      by(:music) => "by(:music)",
      on_beat => "on_beat",
      on_beat(:music) => "on_beat(:music)",
      when_pressed("1") => 'when_pressed("1")',
      when_pressed("1", toggle: true) => 'when_pressed("1", toggle: true)'
    }.each do |value, code|
      assert_equal code, value.code
      assert_equal value, TOPLEVEL_BINDING.eval(code), "#{code} makes the same value again"
    end
  end

  def test_the_top_level_and_asobi_dot_give_the_same_value
    assert_equal by(:slider, :size), Asobi.by(:slider, :size)
    assert_equal by(:mic, :low), Asobi.by(:mic, :low)
    assert_equal on_beat(:music), Asobi.on_beat(:music)
    assert_equal when_pressed("1", toggle: true), Asobi.when_pressed("1", toggle: true)
    # private everywhere, like the shape words: bare, never on another object
    %i[by on_beat when_pressed].each do |word|
      assert Object.private_method_defined?(word), word
      refute 5.respond_to?(word), word
      assert Asobi.respond_to?(word), word
    end
    assert_raises(NoMethodError) { 5.by(:mouse_x) }
    refute_includes Asobi::Shapes::WORDS, :by, "not a shape word: Art makes those private, and by is its reaction word"
    assert_same Asobi::Shapes::WORDS, Object::WORDS, "a bare WORDS still names the shape words"
    assert_kind_of Asobi::Reaction, dot.pulse.by(:mouse_x), "a picture's by is still the reaction word"
  end

  # --- the sliders, in the order they were made ------------------------------

  def test_sliders_keep_the_order_they_were_made_in
    by(:slider, :size)
    by(:slider, "speed")
    by(:slider, "size")
    dot.spin.by(:slider, :angle)
    assert_equal %w[size speed angle], Asobi::Values.sliders
    assert_equal %w[size angle], Asobi::Values.in_order(%w[angle size])
    assert_equal %w[speed old], Asobi::Values.in_order(%w[old speed]), "a name made before this run comes last"
    assert Asobi::Values.sliders.all?(&:frozen?)
  end

  def test_each_run_of_a_sketch_starts_with_no_sliders
    Asobi::Sketch.run("by(:slider, :b)\nby(:slider, :a)\nby(:slider, :b)\nshow circle\n")
    assert_equal %w[b a], Asobi::Values.sliders
    Asobi::Sketch.run("knob = by(:slider, :c)\nshow circle.spin.by(:slider, :a)\n")
    assert_equal %w[c a], Asobi::Values.sliders
    Asobi::Sketch.run("show circle\n")
    assert_empty Asobi::Values.sliders
    by(:slider, :size)
    Asobi::Sketch.forget
    assert_empty Asobi::Values.sliders
  end

  # --- slider names (上限; test/web/canvas-check.js has the same table) ------

  GOOD_NAMES = ["size", "大きさ", "trail length", "a_b-c", "x1", "constructor", "toString", "a" * 32, "𠀋" * 16].freeze
  BAD_NAMES = ["", "1size", "_size", "-size", "size ", "a<b", "a.b", "__proto__", "a" * 33, "𠀋" * 17].freeze

  def test_slider_names_follow_one_rule
    assert_equal 32, Asobi::Canvas.length("𠀋" * 16), "a character outside the BMP is 2, as a browser counts"
    GOOD_NAMES.each do |name|
      value = by(:slider, name)
      assert_equal name, value.args.first
      assert_equal Encoding::UTF_8, value.args.first.encoding
      assert_equal value, by(:slider, name.to_sym), "#{name.inspect}: as a Symbol it is the same slider"
    end
    BAD_NAMES.each do |name|
      e = assert_raises(ArgumentError, name.inspect) { by(:slider, name) }
      assert_includes e.message, "starts with a letter and has up to 32 letters"
      assert_raises(ArgumentError, name.inspect) { by(:slider, name.to_sym) }
      assert_raises(ArgumentError, name.inspect) { dot.spin.by(:slider, name) }
    end
    assert_empty Asobi::Values.sliders & BAD_NAMES, "a bad name is never remembered"
  end

  def test_slider_names_in_other_encodings_and_marks
    assert_equal by(:slider, "size"), by(:slider, "size".encode(Encoding::UTF_16LE))
    assert_equal by(:slider, "大きさ"), by(:slider, "大きさ".encode(Encoding::Shift_JIS))
    assert_equal "été", by(:slider, "été").args.first, "a mark after a letter"
    assert_equal "Größe 2", by(:slider, "Größe 2").args.first
    ["\xFF".b, "\xE3\x81".dup.force_encoding(Encoding::UTF_8), "a\nb", "a\tb", "́a"].each do |name|
      assert_raises(ArgumentError, name.inspect) { by(:slider, name) }
    end
  end

  def test_a_slider_needs_a_name
    [-> { by(:slider) }, -> { by(:slider, nil) }, -> { dot.spin.by(:slider) }, -> { Asobi.by(:slider) }].each do |write|
      e = assert_raises(ArgumentError) { write.call }
      assert_includes e.message, "A slider needs a name, which is also its label"
      assert_includes e.message, "like by(:slider, :size). You gave nil."
    end
    in_language(:ja) do
      e = assert_raises(ArgumentError) { by(:slider) }
      assert_includes e.message, "つまみには名前を付けてください"
      assert_includes e.message, "（いまは nil）。例：by(:slider, :size)"
    end
  end

  def test_a_slider_name_that_breaks_the_rule_teaches_the_rule
    { 3 => "3", 2.5 => "2.5", "" => '""', "1size" => '"1size"', :"a.b" => ':"a.b"', [:size] => "[:size]" }.each do |name, got|
      e = assert_raises(ArgumentError, got) { by(:slider, name) }
      assert_includes e.message, "A slider's name starts with a letter"
      assert_includes e.message, 'by(:slider, "trail length")'
      assert_includes e.message, "You gave #{got}."
    end
    in_language(:ja) do
      e = assert_raises(ArgumentError) { by(:slider, 3) }
      assert_includes e.message, "で 32 字までにしてください（いまは 3）"
      assert_includes e.message, "例：by(:slider, :size)、by(:slider, :大きさ)"
    end
  end

  # --- inside a class that includes Asobi::Art (D15) -------------------------

  def test_a_bare_value_word_inside_a_class_teaches_asobi_dot
    {
      by: picture_class { circle(20).pulse(to: 2).by(by(:slider, :size)) },
      on_beat: picture_class { circle(20).pulse(to: 2).by(on_beat) },
      when_pressed: picture_class { circle(20).pulse(to: 2).by(when_pressed("1")) },
      when_clicked: picture_class { when_clicked },
      while_hovered: picture_class { while_hovered }
    }.each do |word, planet|
      [-> { planet.new.to_art }, -> { planet.new.spin }, -> { Asobi.art(planet.new) }].each do |make|
        e = assert_raises(ArgumentError, word.to_s) { make.call } # not a SystemStackError
        assert_includes e.message, "Inside a class that includes Asobi::Art, #{word} without a receiver"
        assert_includes e.message, "Write a value with Asobi. in front"
        assert_includes e.message, "like #{Asobi::Reactions::IN_CLASS.fetch(word)}"
        assert_empty Thread.current[Asobi::Reactions::FINDING], "#{word}: the watcher lets go of every picture"
      end
    end
    in_language(:ja) do
      planet = picture_class { circle(20).pulse(to: 2).by(on_beat) }
      e = assert_raises(ArgumentError) { planet.new.to_art }
      assert_includes e.message, "受け手なしの on_beat はその絵自身の反応の言葉"
      assert_includes e.message, "例：circle(20).pulse(to: 2).by(Asobi.on_beat)"
    end
  end

  def test_inside_a_class_asobi_dot_makes_the_value
    [
      [picture_class { circle(20).pulse(to: 2).by(Asobi.by(:slider, :size)) }, { slider: "size" }],
      [picture_class { circle(20).pulse(to: 2).by(Asobi.on_beat) }, { beat: "mic" }],
      [picture_class { circle(20).pulse(to: 2).by(Asobi.when_pressed("1")) }, { key: "1" }],
      [picture_class { circle(20).pulse(to: 2).by(Asobi.when_pressed("1", toggle: true)) }, { key: "1", toggle: true }],
      [picture_class { circle(20).pulse(to: 2).by(:slider, :size) }, { slider: "size" }]
    ].each do |planet, fields|
      part = planet.new.to_art
      assert_kind_of Asobi::Reaction, part
      assert_equal "value", part.turn
      fields.each { |name, want| assert_equal want, part.public_send(name), name }
      assert_kind_of Asobi::Art, Asobi.art(planet.new)
    end
    assert_equal %w[size], Asobi::Values.sliders
  end

  # ... and the Asobi. version moves: its reel turns the part by the slider
  # (and by the key's switch), and declares them, as the live view shows a
  # sketch's class.
  def test_inside_a_class_the_asobi_dot_version_moves_by_its_slider
    planet = picture_class do
      [circle(20).pulse(to: 2).by(Asobi.by(:slider, :size)), circle(5).spin(every: 2).by(Asobi.when_pressed("1", toggle: true))].to_art
    end
    reel = Asobi::Reel.of(planet.new)
    assert_equal "canvas", reel["asobi"]
    json = Asobi::Reel.json(reel)
    assert_includes json, '["react",{"turn":"value","slider":"size"},["word",{"is":"pulse"'
    assert_includes json, '["react",{"turn":"value","key":"1","toggle":true},["word",{"is":"spin"'
    assert_equal({ "sliders" => ["size"], "toggles" => ["1"] }, reel["values"])
    shown = Asobi::Sketch.run(<<~RUBY, name: "planet.rb")
      class Planet
        include Asobi::Art
        def to_art = circle(20).pulse(to: 2).by(Asobi.by(:slider, :size))
      end
      show Planet.new
    RUBY
    assert_nil shown["error"]
    assert_equal({ "sliders" => ["size"] }, shown["values"])
    assert_includes Asobi::Reel.json(shown), '["react",{"turn":"value","slider":"size"}'
  ensure
    Asobi::Sketch.forget
  end

  def test_one_picture_inside_another_is_no_loop
    flower = picture_class { circle(10).spin }
    one = flower.new
    garden = picture_class { [one.by(:mouse_x), one.spin] }
    assert_kind_of Array, garden.new.to_art
    assert_kind_of Asobi::Motion, garden.new.by(Asobi.by(:mic, :low)), "one.spin spins by the mic, the rest keeps the clock"
    twice = picture_class { [one, one] }
    assert_equal true, twice.new.when_clicked(toggle: true).toggle
    assert_equal "size", flower.new.by(Asobi.by(:slider, :size)).slider
    assert_empty Thread.current[Asobi::Reactions::FINDING]
  end

  # --- no sums, and no value where a number belongs ----------------------------

  def test_sums_with_values_teach_by
    knob = by(:slider, :size)
    {
      -> { on_beat * knob } => "on_beat * by(:slider, :size)",
      -> { knob + 0.1 } => "by(:slider, :size) + 0.1",
      -> { 2 * knob } => "2 * by(:slider, :size)",
      -> { 1 - knob } => "1 - by(:slider, :size)",
      -> { knob / 2 } => "by(:slider, :size) / 2",
      -> { 0.5 + by(:mic, :low) } => "0.5 + by(:mic, :low)",
      -> { knob - when_pressed("1", toggle: true) } => 'by(:slider, :size) - when_pressed("1", toggle: true)'
    }.each do |sum, got|
      e = assert_raises(TypeError, got) { sum.call }
      assert_includes e.message, "asobi 0.4.0 can't do sums with values (#{got})."
      assert_includes e.message, "like flower.pulse(to: 3).by(by(:slider, :size))"
    end
    in_language(:ja) do
      e = assert_raises(TypeError) { 2 * knob }
      assert_includes e.message, "値の計算はできません（いまは 2 * by(:slider, :size)）"
      assert_includes e.message, "例：flower.pulse(to: 3).by(by(:slider, :size))"
    end
  end

  def test_a_value_where_a_number_belongs_teaches_by
    knob = by(:slider, :size)
    {
      -> { circle(knob) } => %w[circle radius],
      -> { dot.pulse(to: knob) } => %w[pulse to],
      -> { dot.spin(every: knob) } => %w[spin every],
      -> { dot.repeat(knob) } => %w[repeat times]
    }.each do |write, (word, name)|
      e = assert_raises(TypeError, word) { write.call }
      assert_includes e.message, "#{word} needs a number for #{name}; a value like by(:slider, :size) can't stand in for one."
      assert_includes e.message, "like flower.pulse(to: 3).by(by(:slider, :size))"
    end
    e = assert_raises(TypeError) { circle("big") }
    refute_includes e.message, "a value like", "anything else that is no number is as before"
    in_language(:ja) do
      e = assert_raises(TypeError) { dot.pulse(to: on_beat) }
      assert_includes e.message, "pulse の to には数を渡してください。on_beat のような値は数の代わりになりません。"
      assert_includes e.message, "例：flower.pulse(to: 3).by(by(:slider, :size))"
    end
  end

  # --- toggle: and its edges ---------------------------------------------------

  def test_toggle_is_true_or_false
    [1, "yes", nil, :true].each do |bad|
      [-> { dot.spin.when_pressed("1", toggle: bad) }, -> { dot.spin.when_clicked(toggle: bad) },
       -> { when_pressed("1", toggle: bad) }, -> { [dot.spin, dot].to_art.when_clicked(toggle: bad) }].each do |write|
        e = assert_raises(ArgumentError, bad.inspect) { write.call }
        assert_includes e.message, "toggle: can be true or false"
        assert_includes e.message, "You gave #{bad.inspect}."
      end
    end
    in_language(:ja) do
      e = assert_raises(ArgumentError) { dot.spin.when_pressed("1", toggle: "yes") }
      assert_includes e.message, "toggle: には true か false を渡してください（いまは \"yes\"）"
      assert_includes e.message, "例：flower.spin.when_pressed(\"1\", toggle: true)"
    end
  end

  def test_a_switch_and_a_value_need_their_key
    [-> { when_pressed }, -> { when_pressed(toggle: true) }, -> { Asobi.when_pressed },
     -> { dot.spin.when_pressed(toggle: true) }, -> { dot.pulse.by(when_pressed) }].each do |write|
      e = assert_raises(ArgumentError) { write.call }
      assert_includes e.message, "when_pressed needs its key here"
      assert_includes e.message, "flower.spin.when_pressed(\"1\", toggle: true)"
    end
    assert_nil dot.spin.when_pressed.key, "the motion word without toggle: still takes any key"
    assert_raises(ArgumentError) { when_pressed("a b") }
    in_language(:ja) do
      e = assert_raises(ArgumentError) { dot.spin.when_pressed(toggle: true) }
      assert_includes e.message, "キーを書いてください。例：when_pressed(\"1\")、flower.spin.when_pressed(\"1\", toggle: true)"
    end
  end

  def test_toggle_on_a_word_without_one_teaches_where_it_belongs
    [
      [:while_hovered, -> { dot.spin.while_hovered(toggle: true) }],
      [:on_beat, -> { dot.pulse.on_beat(toggle: true) }],
      [:on_beat, -> { on_beat(toggle: true) }],
      [:on_beat, -> { dot.pulse.on_beat(:music, toggle: false) }],
      [:by, -> { dot.pulse.by(:mouse_x, toggle: true) }],
      [:by, -> { by(:mic, toggle: true) }],
      [:while_hovered, -> { [dot.spin, dot].to_art.while_hovered(toggle: true) }]
    ].each do |word, write|
      e = assert_raises(ArgumentError, word.to_s) { write.call }
      assert_includes e.message, "#{word} has no toggle:."
      assert_includes e.message, "like flower.spin.when_clicked(toggle: true)."
    end
    in_language(:ja) do
      e = assert_raises(ArgumentError) { dot.spin.while_hovered(toggle: true) }
      assert_includes e.message, "while_hovered には toggle: はありません。"
      assert_includes e.message, "例：flower.spin.when_clicked(toggle: true)"
    end
  end

  # --- a value after a motion ------------------------------------------------------

  def test_a_value_after_a_motion_says_what_it_follows
    pulse = dot.pulse(to: 3)
    knob = by(:slider, :size)
    [
      [pulse.by(knob), { slider: "size" }],
      [pulse.by(:slider, :size), { slider: "size" }],
      [pulse.by(on_beat), { beat: "mic" }],
      [pulse.by(on_beat(:music)), { beat: "music" }],
      [pulse.by(when_pressed("1")), { key: "1" }],
      [pulse.by(when_pressed("1", toggle: true)), { key: "1", toggle: true }],
      [pulse.by(by(:mic, :low)), { from: "mic", what: "low" }],
      [pulse.by(by(:mouse_x)), { from: "mouse_x" }]
    ].each do |part, fields|
      assert_kind_of Asobi::Reaction, part
      assert_same pulse, part.motion
      assert_equal "value", part.turn
      want = { key: nil, from: nil, what: nil, sound: nil, slider: nil, toggle: nil, beat: nil, band: nil, bands: nil }.merge(fields)
      assert_equal want, part.to_h.except(:motion, :turn), part.inspect
    end
    assert_equal pulse.by(:mic, :low), pulse.by(by(:mic, :low)), "the same part as 0.3's writing"
    assert_equal pulse.by(knob), pulse.by(:slider, "size")
    refute_equal pulse.by(knob), pulse.by(:slider, :angle)
    refute_equal pulse.by(when_pressed("1")), pulse.by(when_pressed("1", toggle: true))
    assert_includes pulse.by(knob).inspect, 'value slider "size"'
    assert_includes pulse.by(on_beat(:music)).inspect, "value beat music"
    assert_includes pulse.by(when_pressed("1", toggle: true)).inspect, "value 1 toggle"
  end

  def test_one_value_moves_many_pictures
    knob = by(:slider, :size)
    parts = [dot.pulse(to: 3).by(knob), Asobi.square(size: 8).spin.by(knob), [dot, dot.spin].to_art.by(knob)]
    assert(parts.all? { _1.slider == "size" })
    assert_equal %w[size], Asobi::Values.sliders
  end

  def test_by_with_a_value_takes_nothing_more
    e = assert_raises(ArgumentError) { dot.pulse.by(by(:slider, :size), :low) }
    assert_includes e.message, "by can follow :mouse_x, :mouse_y, :mic, :music, :slider"
    assert_raises(ArgumentError) { by(by(:mouse_x)) }
    assert_raises(ArgumentError) { dot.flash.by(on_beat) }
  end

  def test_on_a_motion_that_keeps_the_page_clock_the_plan_carries_the_value
    sized = dot.spin.pulse.by(by(:slider, :size))
    assert_instance_of Asobi::Motion, sized
    assert_equal ["value", "size", nil, nil], [sized.plan.turn, sized.plan.slider, sized.plan.from, sized.plan.beat]
    beat = dot.spin.pulse.by(on_beat(:music))
    assert_equal "music", beat.plan.beat
    switch = dot.spin.pulse.when_pressed("1", toggle: true)
    assert_equal ["key", "1", true], [switch.plan.turn, switch.plan.key, switch.plan.toggle]
    sounding = switch.sounding(:pop)
    assert_equal [true, "pop"], [sounding.plan.toggle, sounding.plan.sound]
  end

  def test_a_switch_can_sound_and_a_value_cannot
    pulse = dot.pulse
    pressed = pulse.when_pressed("1", toggle: true)
    assert_equal pressed.to_h.merge(sound: "pop"), pressed.sounding(:pop).to_h
    clicked = pulse.when_clicked(toggle: true)
    assert_equal clicked.to_h.merge(sound: 60), clicked.sounding(:c4).to_h
    {
      -> { pulse.by(by(:slider, :size)).sounding(:pop) } => "by(:slider, :size)",
      -> { pulse.by(:slider, "trail length").sounding(:pop) } => 'by(:slider, :"trail length")',
      -> { pulse.by(on_beat(:music)).sounding(:pop) } => "by(on_beat(:music))",
      -> { pulse.by(when_pressed("2", toggle: true)).sounding(:pop) } => 'by(when_pressed("2", toggle: true))',
      -> { dot.spin.pulse.by(when_pressed("2")).sounding(:pop) } => 'by(when_pressed("2"))',
      -> { dot.spin.pulse.by(:slider, :size).sounding(:pop) } => "by(:slider, :size)"
    }.each do |write, by|
      e = assert_raises(ArgumentError, by) { write.call }
      assert_includes e.message, "#{by} follows a value, so there is no moment to play a sound at."
    end
  end

  # --- the bands of a sound: by(:music, bands: n) ------------------------------------

  def test_bands_are_a_frozen_list_of_values_the_lowest_first
    bands = by(:music, bands: 32)
    assert_instance_of Array, bands
    assert bands.frozen?
    assert_equal 32, bands.size
    assert(bands.all? { _1.is_a?(Asobi::Value) && _1.frozen? && _1.args.frozen? })
    assert_equal [["band", ["music", 0, 32]], ["band", ["music", 1, 32]], ["band", ["music", 31, 32]]], [bands[0], bands[1], bands[-1]].map { [_1.source, _1.args] }
    assert_equal by(:music, bands: 32), bands, "the same writing is the same list"
    assert_equal bands[3], by(:music, bands: 32)[3], "the same band is =="
    refute_equal bands[3], by(:music, bands: 32)[4]
    refute_equal bands[3], by(:music, bands: 16)[3], "a band of another number of bands"
    refute_equal bands[3], by(:mic, bands: 32)[3]
    assert_equal bands[3].hash, by(:music, bands: 32)[3].hash
    assert_equal "#<asobi value: music band 3 of 32>", bands[3].inspect
    assert_equal "#<asobi value: mic band 0 of 1>", by(:mic, bands: 1).first.inspect
    assert_equal [1, 8, 64], [1, 8, 64].map { by(:music, bands: _1).size }
    assert_equal bands.first, bands.map { _1 }.first, "a Ruby Array: map, each_with_index, first"
  end

  def test_a_band_is_written_as_the_list_it_came_from
    assert_equal "by(:music, bands: 32)[3]", by(:music, bands: 32)[3].code
    assert_equal "by(:mic, bands: 8)[0]", by(:mic, bands: 8)[0].code
    assert_equal({ from: "music", band: 3, bands: 32 }, by(:music, bands: 32)[3].reaction)
    assert_equal({ from: "mic", band: 7, bands: 8 }, by(:mic, bands: 8).last.reaction)
    assert_equal({ from: "mic", what: "low" }, by(:mic, :low).reaction, "no bands, as before")
    assert_equal by(:music, bands: 4), Asobi.by(:music, bands: 4), "Asobi.by and the bare by are the same"
  end

  def test_bands_need_a_whole_number_from_1_to_64
    [0, -1, 2.5, "8", nil.to_s, :eight, [8], true].each do |n|
      e = assert_raises(ArgumentError, n.inspect) { by(:music, bands: n) }
      assert_includes e.message, "by needs a whole number of bands (1 or more), like by(:music, bands: 32). You gave #{n.inspect}."
    end
    e = assert_raises(ArgumentError) { by(:music, bands: 65) }
    assert_includes e.message, "by needs bands to be from 1 to 64, like by(:music, bands: 32). You gave 65."
    assert_equal 64, by(:music, bands: 64).size
    assert_equal 8, by(:music, bands: 8.0).size, "a whole float is whole"
    assert_equal 8, by(:music, bands: 8.0).first.args.last
    e = assert_raises(TypeError) { by(:music, bands: by(:slider, :n)) }
    assert_includes e.message, "by(:slider, :n)"
    in_language(:ja) do
      e = assert_raises(ArgumentError) { by(:music, bands: 0) }
      assert_equal "by の bands には 1 以上の整数を渡してください（いまは 0）。例：by(:music, bands: 32)", e.message
      e = assert_raises(ArgumentError) { by(:music, bands: 65) }
      assert_equal "by の bands には 1 から 64 までの数を渡してください（いまは 65）。例：by(:music, bands: 32)", e.message
    end
  end

  def test_bands_go_with_a_sound_alone
    {
      -> { by(:slider, :size, bands: 8) } => "by(:slider, :size, bands: 8)",
      -> { by(:mouse_x, bands: 4) } => "by(:mouse_x, bands: 4)",
      -> { by(:music, :low, bands: 8) } => "by(:music, :low, bands: 8)",
      -> { Asobi.by(:mic, :pitch, bands: 8) } => "by(:mic, :pitch, bands: 8)"
    }.each do |write, got|
      e = assert_raises(ArgumentError, got) { write.call }
      assert_includes e.message, "bands: splits a sound into bands, so it goes with :mic or :music alone, like by(:music, bands: 32). You gave #{got}."
    end
    in_language(:ja) do
      e = assert_raises(ArgumentError) { by(:mouse_x, bands: 4) }
      assert_equal "bands: は音を帯に分けるので、:mic か :music だけと一緒に書きます（いまは by(:mouse_x, bands: 4)）。例：by(:music, bands: 32)", e.message
    end
    assert_includes assert_raises(ArgumentError) { by(:sound, bands: 4) }.message, "by can follow", "a wrong source is its own error"
    assert_includes assert_raises(ArgumentError) { by(:music, bands: 8, toggle: true) }.message, "no toggle"
  end

  def test_bands_on_a_motion_teach_to_make_the_list_first
    pulse = dot.pulse(to: 3)
    bands = by(:music, bands: 8)
    [-> { pulse.by(:music, bands: 8) }, -> { pulse.by(bands) }, -> { dot.spin.pulse.by(bands) },
     -> { dot.pulse.by(:mic, bands: 2) }].each do |write|
      e = assert_raises(ArgumentError) { write.call }
      assert_includes e.message, "bands: makes a list of values, one for each band, so it can't move one motion. " \
                                 "Make the list and give each bar its band, like by(:music, bands: 32).map { |band| bar.by(band) }"
    end
    in_language(:ja) do
      e = assert_raises(ArgumentError) { pulse.by(:music, bands: 8) }
      assert_includes e.message, "bands: は帯ごとの値の並びを作るので、1つの動きには付けられません。"
      assert_includes e.message, "例：by(:music, bands: 32).map { |band| bar.by(band) }"
    end
  end

  def test_one_band_moves_a_picture_like_any_value
    pulse = dot.pulse(to: 3)
    part = pulse.by(by(:music, bands: 8)[3])
    assert_kind_of Asobi::Reaction, part
    assert_equal ["value", "music", 3, 8, nil], [part.turn, part.from, part.band, part.bands, part.what]
    assert_equal part, pulse.by(by(:music, bands: 8)[3])
    refute_equal part, pulse.by(by(:music, bands: 8)[4])
    refute_equal part, pulse.by(by(:music, bands: 16)[3])
    refute_equal part, pulse.by(:music)
    assert_includes part.inspect, "value music band 3 of 8"
    bars = by(:music, bands: 4).map { pulse.by(_1) }
    assert_equal [0, 1, 2, 3], bars.map(&:band)
    assert_equal 4, bars.uniq.size
    moving = dot.spin.pulse.by(by(:mic, bands: 8).last)
    assert_equal ["value", "mic", 7, 8], [moving.plan.turn, moving.plan.from, moving.plan.band, moving.plan.bands]
    assert_equal({ turn: "value", from: "music", band: 3, bands: 8 }, Asobi::Drawing.turn(part))
    assert_equal({ turn: "value", from: "mic", band: 7, bands: 8 }, Asobi::Drawing.turn(moving.plan))
  end

  def test_a_band_follows_in_the_ruby_picture_as_value_zero
    bars = by(:music, bands: 3).map { dot.pulse(to: 3).by(_1) }.to_art
    rest = [dot, dot, dot].to_art
    assert_equal rest.to_svg.scan("<circle").size, bars.to_svg.scan("<circle").size
    Dir.mktmpdir do |dir|
      path = File.join(dir, "bars.svg")
      bars.save(path)
      assert_equal bars.to_svg, File.read(path, encoding: "UTF-8")
      refute_includes File.read(path, encoding: "UTF-8"), "<script"
    end
  end

  def test_inside_a_class_a_bare_by_with_bands_teaches_asobi_dot_first
    planet = picture_class { by(:music, bands: 8).first }
    e = assert_raises(ArgumentError) { planet.new.to_art }
    assert_includes e.message, "Inside a class that includes Asobi::Art, by without a receiver"
    fine = picture_class { circle(20).pulse(to: 2).by(Asobi.by(:music, bands: 8)[2]) }
    assert_equal 2, fine.new.to_art.band
  end

  def test_with_pure_asobi_dot_makes_the_bands
    out = IO.popen([RbConfig.ruby, "-I", File.expand_path("../lib", __dir__), "-e",
                    'require "asobi/pure"; v = Asobi.by(:mic, bands: 4); puts v.size, v.last.code, Object.private_method_defined?(:by)'],
                   err: [:child, :out], &:read)
    assert_equal ["4", "by(:mic, bands: 4)[3]", "false"], out.lines.map(&:chomp)
  end
end
