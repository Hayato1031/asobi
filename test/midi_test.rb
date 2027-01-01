# frozen_string_literal: true

require_relative "test_helper"
require "json"

# The words of MIDI (DESIGN.md section 19, Web MIDI) and what they become in
# the reel: by(:midi, ...), on_midi, bpm on_midi(:clock). What the browser
# makes of it: midi_player_test.rb.
class MidiTest < Minitest::Test
  DOT = Asobi.circle(10)

  def reel(art) = JSON.parse(Asobi::Reel.json(Asobi::Reel.of(art.to_art)))

  # The heads of a reel's reacts, in the order they are written.
  def heads(art)
    found = []
    look = lambda do |node|
      case node
      when Array
        found << node[1] if node[0] == "react"
        node.each(&look)
      when Hash then node.each_value(&look)
      end
    end
    made = reel(art)
    look.call([made["shared"], made["scene"]])
    found
  end

  def refused(key, **vars)
    error = assert_raises(ArgumentError) { yield }
    assert_equal Asobi::Messages.text(key, **vars), error.message
  end

  # Every way to write a value, the name it has and how it is written again.
  VALUES = {
    -> { by(:midi, cc: 21) } => [{ midi: "cc:21" }, "by(:midi, cc: 21)"],
    -> { by(:midi, cc: 0, channel: 16) } => [{ midi: "cc:0@16" }, "by(:midi, cc: 0, channel: 16)"],
    -> { by(:midi, note: 127) } => [{ midi: "note:127" }, "by(:midi, note: 127)"],
    -> { by(:midi, note: 36, channel: 1) } => [{ midi: "note:36@1" }, "by(:midi, note: 36, channel: 1)"],
    -> { by(:midi, :pitch) } => [{ midi: "pitch" }, "by(:midi, :pitch)"],
    -> { by(:midi, :pitch, channel: 2) } => [{ midi: "pitch@2" }, "by(:midi, :pitch, channel: 2)"],
    -> { on_midi } => [{ midi: "note:*", hit: true }, "on_midi"],
    -> { on_midi(channel: 10) } => [{ midi: "note:*@10", hit: true }, "on_midi(channel: 10)"],
    -> { on_midi(note: 36) } => [{ midi: "note:36", hit: true }, "on_midi(note: 36)"],
    -> { on_midi(cc: 41, channel: 3) } => [{ midi: "cc:41@3", hit: true }, "on_midi(cc: 41, channel: 3)"],
    -> { on_midi(note: 36, toggle: true) } => [{ midi: "note:36", hit: true, toggle: true }, "on_midi(note: 36, toggle: true)"],
    -> { on_midi(toggle: true) } => [{ midi: "note:*", hit: true, toggle: true }, "on_midi(toggle: true)"]
  }.freeze

  def test_every_way_to_write_a_value
    VALUES.each do |write, (reaction, code)|
      value = instance_exec(&write)
      assert_kind_of Asobi::Value, value, code
      assert_equal reaction, value.reaction, code
      assert_equal code, value.code
      assert_equal value, instance_eval(value.code), "#{code}: written again, the same"
      assert_equal value.hash, instance_eval(code).hash
    end
    assert_equal VALUES.size, VALUES.keys.map { instance_exec(&_1) }.uniq.size
  end

  def test_a_value_goes_where_a_slider_goes
    knob = by(:midi, cc: 21)
    assert_equal [{ "turn" => "value", "midi" => "cc:21" }], heads(DOT.pulse.by(knob))
    assert_equal heads(DOT.pulse.by(knob)), heads(DOT.pulse.by(:midi, cc: 21)), "after a motion: the same"
    assert_equal [{ "turn" => "value", "midi" => "pitch@2" }], heads(DOT.pulse.by(:midi, :pitch, channel: 2))
    assert_equal ["cc:21"], reel(circle(10 + (knob * 40)))["values"]["midi"], "a sum"
    curve = heads(DOT.pulse.by((knob * 2).clamp(0, 1)))[0]
    assert_equal ["value", "cc:21"], curve.values_at("turn", "midi")
    assert_operator curve["curve"].size, :>, 2
    band = [by(:midi, note: 1), by(:midi, note: 2)].map { |v| DOT.pulse.by(v) }.to_art
    assert_equal %w[note:1 note:2], reel(band)["values"]["midi"]
  end

  # As on_osc: after a motion once, on its own a value from 1 to 0.
  def test_on_midi_after_a_motion_and_on_its_own
    assert_equal [{ "turn" => "midi", "midi" => "note:36" }], heads(DOT.pulse.on_midi(note: 36))
    assert_equal [{ "turn" => "midi", "midi" => "note:*" }], heads(DOT.pulse.on_midi)
    assert_equal [{ "turn" => "midi", "midi" => "cc:41", "sound" => "kick" }], heads(DOT.pulse.on_midi(cc: 41).sounding(:kick))
    assert_equal [{ "turn" => "midi", "midi" => "note:36", "note" => 60 }], heads(DOT.pulse.on_midi(note: 36).sounding(:c4))
    assert_equal [{ "turn" => "midi", "midi" => "note:36", "toggle" => true }], heads(DOT.pulse.on_midi(note: 36, toggle: true))
    assert_equal [{ "turn" => "value", "midi" => "note:36", "hit" => true }], heads(DOT.pulse.by(on_midi(note: 36)))
    assert_equal [{ "turn" => "value", "midi" => "note:36", "hit" => true, "toggle" => true }], heads(DOT.pulse.by(on_midi(note: 36, toggle: true)))
    sent = reel(DOT.pulse.on_midi(note: 36).sending("/hit", by(:midi, note: 36)))
    assert_equal [["/hit", { "turn" => "value", "midi" => "note:36" }]], sent["sends"]
  end

  # Each name once, in the order they come; the switches among the toggles too.
  def test_the_reel_names_what_it_follows
    art = DOT.pulse.by(:midi, cc: 21) + DOT.pulse.on_midi(note: 36, toggle: true) + DOT.fade.by(:midi, cc: 21) + DOT.spin.on_midi(note: 36) +
          DOT.spin.when_pressed("1", toggle: true)
    assert_equal({ "toggles" => ["note:36", "1"], "midi" => ["cc:21", "note:36"] }, reel(art)["values"])
    refute reel(DOT.pulse.by(:slider, :size))["values"].key?("midi"), "a picture without MIDI: as it was"
  end

  def test_screen_effects_and_what_is_sent
    made = JSON.parse(Asobi::Reel.json(Asobi::Reel.of(DOT.to_art, glitch: on_midi(note: 36), feedback: by(:midi, cc: 1), crt: on_midi(cc: 2, toggle: true))))
    assert_equal({ "turn" => "value", "midi" => "note:36", "hit" => true }, made["screen"]["glitch"])
    assert_equal({ "turn" => "value", "midi" => "cc:1" }, made["screen"]["feedback"])
    assert_equal %w[cc:1 cc:2 note:36], made["values"]["midi"].sort
    assert_equal ["cc:2"], made["values"]["toggles"]
    code = %(require "asobi/pure"\nAsobi.send_osc "/cutoff", Asobi.by(:midi, cc: 21) * 70 + 60\nAsobi.show Asobi.circle(9)\n)
    sent = JSON.parse(Asobi::Reel.json(Asobi::Sketch.run(code)))
    assert_equal ["cc:21"], sent["values"]["midi"]
    assert_equal "/cutoff", sent["sends"][0][0]
  end

  def test_thirty_two_at_most
    many = ->(n) { Array.new(n) { |i| DOT.pulse.by(:midi, cc: i) }.to_art }
    assert_equal 32, reel(many[32])["values"]["midi"].size
    refused(:too_many_midi, count: 33, max: 32) { reel(many[33]) }
    bpm on_midi(:clock)
    assert_equal 32, reel(many[32].to_art + DOT.spin(beats: 4))["values"]["midi"].size, "the clock is none of them"
  end

  def test_the_beat_of_a_midi_clock
    assert_equal 128, bpm(on_midi(:clock), start: 128)
    made = reel(DOT.spin(beats: 4))
    assert_equal({ "bpm" => 128, "midi" => "clock" }, made["tempo"])
    refute made.key?("values")
    assert_equal "on_midi(:clock)", on_midi(:clock).code
    assert_equal made["tempo"], reel(DOT.spin(every: 4))["tempo"], "also when nothing is in beats: L tells it"
    assert_equal 90, bpm(90)
    assert_equal({ "bpm" => 90 }, reel(DOT.spin(beats: 4))["tempo"], "a number again: no clock")
    refute reel(DOT.spin(every: 4)).key?("tempo")
  end

  # ---- what is written another way ----

  def test_the_number_goes_with_its_name
    { [] => "by(:midi)", [21] => "by(:midi, 21)", [:low] => "by(:midi, :low)", [:clock] => "by(:midi, :clock)" }.each do |given, code|
      error = assert_raises(ArgumentError, code) { by(:midi, *given) }
      assert_includes error.message, code
      assert_includes error.message, "by(:midi, cc: 21)", "a line that works"
    end
    [36, :pitch, "36"].each { |given| assert_includes assert_raises(ArgumentError) { on_midi(given) }.message, "on_midi(note: 36)" }
    assert_includes assert_raises(ArgumentError) { by(:midi, channel: 2) }.message, "by(:midi, channel: 2)"
  end

  def test_whole_numbers_from_0_to_127_and_channels_from_1_to_16
    [-1, 128, 1.5, 1.0, "21", :c4, Float::NAN].each do |bad|
      [-> { by(:midi, cc: bad) }, -> { by(:midi, note: bad) }, -> { on_midi(note: bad) }, -> { DOT.pulse.on_midi(cc: bad) }, -> { DOT.pulse.by(:midi, note: bad) }].each do |write|
        message = assert_raises(ArgumentError, bad.inspect) { write.call }.message
        assert_includes message, "0 to 127"
        assert_includes message, "You gave #{bad.inspect}"
      end
    end
    assert_includes assert_raises(ArgumentError) { by(:midi, note: :c4) }.message, "by(:midi, note: 60)", "the number of that note"
    [0, 17, 1.5, "2", :all].each do |bad|
      message = assert_raises(ArgumentError, bad.inspect) { by(:midi, cc: 1, channel: bad) }.message
      assert_includes message, "1 to 16"
      assert_includes message, "You gave #{bad.inspect}"
    end
  end

  # What an error offers can be written as it stands.
  def test_the_lines_the_errors_offer_work
    [-> { by(:midi) }, -> { by(:midi, 200) }, -> { by(:midi, cc: 128) }, -> { by(:midi, note: :c4) }, -> { by(:midi, cc: 1, channel: 0) },
     -> { by(:midi, cc: 1, note: 2) }, -> { by(:midi, :pitch, note: 2) }, -> { on_midi(36) }, -> { on_midi(cc: 3, note: 4) }, -> { on_midi(note: -1) },
     -> { by(:slider, :size, cc: 21) }].each do |write|
      message = assert_raises(ArgumentError) { instance_exec(&write) }.message
      line = message[/like ((?:by|on_midi)\((?:[^()]|\([^()]*\))*\))/, 1]
      assert line, message
      assert_kind_of Asobi::Value, instance_eval(line), message
    end
  end

  def test_one_thing_at_a_time_and_only_with_midi
    [-> { by(:midi, cc: 1, note: 2) }, -> { by(:midi, :pitch, cc: 1) }, -> { on_midi(cc: 1, note: 2) }, -> { on_midi(:clock, channel: 1) }, -> { on_midi(:clock, toggle: true) }].each do |write|
      assert_includes assert_raises(ArgumentError) { instance_exec(&write) }.message, "one thing at a time"
    end
    [-> { by(:slider, :size, cc: 21) }, -> { by(:mic, note: 1) }, -> { by(:mouse_x, channel: 1) }, -> { DOT.pulse.by(by(:mic), cc: 1) }, -> { by(:music, bands: 4, cc: 1) }].each do |write|
      assert_includes assert_raises(ArgumentError) { instance_exec(&write) }.message, "they go with :midi"
    end
    assert_raises(ArgumentError) { by(:midi, cc: 1, in: 0..127) }
    assert_raises(ArgumentError) { by(:midi, cc: 1, start: 0.5) }
    assert_raises(ArgumentError) { on_midi(note: 1, toggle: 1) }
  end

  # The line it says to write works.
  def test_a_clock_with_something_else_is_told_the_line_for_a_clock
    [-> { by(:midi, :clock, cc: 1) }, -> { by(:midi, "clock", channel: 2) }, -> { on_midi(:clock, note: 1) }].each do |write|
      %i[en ja].each do |language|
        message = in_language(language) { assert_raises(ArgumentError) { instance_exec(&write) }.message }
        assert_equal "bpm on_midi(:clock)", message[/bpm .*\z/]
      end
    end
    assert_equal 120, instance_eval("bpm on_midi(:clock)")
  end

  def test_the_clock_is_for_bpm
    [-> { circle(on_midi(:clock)) }, -> { circle(on_midi(:clock) * 40) }, -> { DOT.pulse.by(on_midi(:clock)) }, -> { DOT.pulse.on_midi(:clock) },
     -> { Asobi::Reel.of(DOT.to_art, glitch: on_midi(:clock)) }].each do |write|
      refused(:midi_clock_is_for_bpm) { instance_exec(&write) }
    end
    [-> { bpm on_midi(note: 36) }, -> { bpm on_midi(:clock) * 2 }, -> { bpm by(:midi, cc: 1) }, -> { bpm :clock }, -> { bpm "/beat" }].each do |write|
      assert_includes assert_raises(ArgumentError) { instance_exec(&write) }.message, "bpm on_midi(:clock)"
    end
  end

  def test_it_needs_a_motion_and_the_canvas
    assert_includes assert_raises(ArgumentError) { DOT.on_midi }.message, "flower.pulse.on_midi(note: 36)"
    assert_raises(ArgumentError) { DOT.pulse.by(:midi, cc: 1).sounding(:pop) }
    [DOT.pulse.on_midi, DOT.pulse.by(:midi, cc: 1), circle(by(:midi, cc: 1) * 9)].each do |art|
      refused(:svg_values) { Asobi::Reel.of(art.to_art, renderer: :svg) }
    end
  end

  class Pad
    include Asobi::Art

    def initialize(&draw) = @draw = draw
    def to_art = instance_exec(&@draw)
  end

  def test_in_a_class_of_your_own
    assert_equal ["note:36"], reel(Pad.new { circle(20).pulse.on_midi(note: 36) })["values"]["midi"]
    assert_equal ["cc:21"], reel(Pad.new { circle(Asobi.by(:midi, cc: 21) * 20) })["values"]["midi"]
    assert_equal ["note:1"], reel(Pad.new { circle(20).pulse.by(Asobi.on_midi(note: 1)) })["values"]["midi"]
    assert_includes assert_raises(ArgumentError) { reel(Pad.new { circle(20).pulse.by(by(:midi, cc: 21)) }) }.message, "Asobi.by(:midi, cc: 21)"
    assert_includes assert_raises(ArgumentError) { reel(Pad.new { circle(on_midi(note: 36) * 9) }) }.message, "Asobi.on_midi(note: 36)"
  end

  # A clean name: nothing but these goes into a reel, and check.js knows them all.
  def test_every_name_is_one_check_js_takes
    pattern = Regexp.new(File.read(File.expand_path("../lib/asobi/web/check.js", __dir__), encoding: "UTF-8")[%r{"~": word\(/\^(.*?)\$/\)}, 1].then { "\\A#{_1}\\z" })
    names = [*0..127].flat_map { |n| ["cc:#{n}", "note:#{n}"] } + [*1..16].flat_map { |c| ["cc:7@#{c}", "note:*@#{c}", "pitch@#{c}"] } + ["note:*", "pitch"]
    assert_empty names.grep_v(pattern)
    assert_empty %w[cc:128 cc:-1 cc:01 cc:1.0 cc:* note:200 note: pitch@0 pitch@17 pitch:1 note:1@ cc:1@01 CC:1 osc:1 clock].grep(pattern)
  end
end
