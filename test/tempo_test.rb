# frozen_string_literal: true

require_relative "test_helper"
require "json"
require "tmpdir"
require "open3"
require "rbconfig"

# bpm and beats: motions written in beats of a tempo (DESIGN.md sections 3 and 8).
class TempoTest < Minitest::Test
  def setup
    super
    Asobi::Sketch.forget
  end

  def teardown
    Asobi::Sketch.forget
  end

  # Every motion word, with its loop in beats and in seconds.
  WORDS = {
    spin: ->(a, **o) { a.spin(**o) }, pulse: ->(a, **o) { a.pulse(**o) }, sway: ->(a, **o) { a.sway(**o) },
    orbit: ->(a, **o) { a.orbit(**o) }, fade: ->(a, **o) { a.fade(**o) }, flash: ->(a, **o) { a.flash(**o) },
    bounce: ->(a, **o) { a.bounce(**o) }, drift: ->(a, **o) { a.drift(**o) },
    shift_color: ->(a, **o) { a.shift_color(:navy, :gold, **o) },
    animate: ->(a, **o) { a.animate(**o) { |pic, t| pic.rotate(t * 360).scale(1 + t) } }
  }.freeze

  def same_motion(a, b, message = nil)
    assert_equal a.every, b.every, message
    [0, 0.3, 0.77, 1.5, a.every / 2, a.every * 0.9].each { |t| assert_equal a.at(t), b.at(t), "#{message} at #{t}" }
  end

  # --- the words -------------------------------------------------------------

  def test_bpm_is_120_until_set
    assert_equal 120.0, bpm
    assert_instance_of Float, bpm
    assert_equal 0.5, beats
    assert_equal 2.0, beats(4)
    assert_equal 0.125, beats(0.25)
  end

  def test_bpm_sets_the_tempo_and_answers_it
    assert_equal 128.0, bpm(128)
    assert_instance_of Float, bpm(128)
    assert_equal 128.0, bpm
    assert_equal 1.875, beats(4)
    assert_equal 60 / 128.0, beats
    assert_equal 90.0, bpm(Rational(180, 2))
    assert_equal 75.5, bpm(75.5)
  end

  def test_beat_is_beats
    assert_equal beats(2), beat(2)
    assert_equal beats, beat
    bpm 100
    assert_equal 0.6, beat
  end

  def test_the_words_are_private_everywhere
    assert_raises(NoMethodError) { 5.bpm }
    assert_raises(NoMethodError) { 5.bpm(140) }
    assert_raises(NoMethodError) { "x".beats }
    assert_raises(NoMethodError) { [].beat }
    assert_raises(NoMethodError) { circle.beats }
    assert_raises(NoMethodError) { circle.spin.bpm }
    assert_equal 120.0, bpm, "nothing above changed the tempo"
  end

  class Metronome
    include Asobi::Art

    def to_art = circle(beats(1) * 20)
  end

  def test_inside_a_class_that_includes_art
    assert_equal circle(10), Metronome.new.to_art
    assert_raises(NoMethodError) { Metronome.new.beats }
  end

  def test_asobi_bpm_and_beats
    assert_equal 120.0, Asobi.bpm
    Asobi.bpm(150)
    assert_equal 150.0, bpm, "one tempo: the module's and the bare word's"
    assert_equal 0.8, Asobi.beats(2)
    assert_equal 0.4, Asobi.beat
  end

  # --- beats: on the motion words -------------------------------------------

  def test_every_motion_word_takes_beats
    WORDS.each do |name, word|
      same_motion word.call(square, every: 3), word.call(square, beats: 6), name
      same_motion word.call(flower, every: 0.5), word.call(flower, beats: 1), name
    end
  end

  def test_beats_follow_the_tempo
    bpm 128
    WORDS.each do |name, word|
      assert_in_delta 8 * 60 / 128.0, word.call(square, beats: 8).every, 1e-12, name
    end
    assert_equal 3.75, circle.spin(beats: 8).every
  end

  def test_spin_in_beats_is_spin_in_seconds_at_120_bpm
    a = flower.spin(beats: 8)
    b = flower.spin(every: 4)
    same_motion a, b
    # (the reel says that they are beats, and of which tempo: section 19)
    reel = JSON.generate(Asobi::Reel.of(a)).sub('"tempo":{"bpm":120},', "").sub('{"beats":8}', "4")
    assert_equal JSON.generate(Asobi::Reel.of(b)), reel
    assert_equal flower.spin(4).at(1), a.at(1)
  end

  def test_beats_written_with_beats_too
    bpm 140
    same_motion circle(3).move(right: 9).spin(every: beats(8)), circle(3).move(right: 9).spin(beats: 8)
    same_motion star.animate(beats(2)) { |s, t| s.rotate(t * 90) }, star.animate(beats: 2) { |s, t| s.rotate(t * 90) }
    assert_equal beats(4), Asobi.motion(beats(4)) { circle }.every
    assert_equal 60 * 4 / 140.0, Asobi.motion(beats(4)) { circle }.every
  end

  def test_beats_do_where_ruby_wants_a_whole_number
    assert_equal :c, %i[a b c][beats(4)]
    assert_equal "abab", "ab" * beats(4)
    assert_equal [1, 2], [1, 2, 3].first(beats(4))
    assert_equal [0, 0], Array.new(beats(5), 0)
  end

  def test_one_by_one_and_trail_take_seconds_from_beats
    dots = circle(3).repeat(6).in_ring(20)
    same_motion dots.pulse(beats: 2).one_by_one(gap: beats(0.25)), dots.pulse(every: 1).one_by_one(gap: 0.125)
    same_motion dots.spin(beats: 8).trail(gap: beats(0.125)), dots.spin(every: 4).trail(gap: 0.0625)
    bpm 128
    staggered = dots.pulse(beats: 2).one_by_one(gap: beats(0.25))
    same_motion staggered, dots.pulse(every: 60 * 2 / 128.0).one_by_one(gap: 60 * 0.25 / 128.0)
    same_motion dots.spin(beats: 8).trail(gap: beats(0.125)), dots.spin(every: 3.75).trail(gap: 60 * 0.125 / 128.0)
  end

  # --- mistakes teach ---------------------------------------------------------

  def test_bpm_needs_a_number_above_0
    [0, -120, 0.0].each do |bad|
      error = assert_raises(ArgumentError) { bpm bad }
      assert_includes error.message, "bpm 128"
      assert_includes error.message, bad.inspect
    end
    assert_includes assert_raises(TypeError) { bpm "fast" }.message, "bpm 128"
    assert_raises(TypeError) { bpm :fast }
    assert_raises(TypeError) { bpm Float::INFINITY }
    assert_raises(TypeError) { bpm Float::NAN }
    assert_equal 120.0, bpm, "a mistake leaves the tempo as it was"
    in_language(:ja) do
      message = assert_raises(ArgumentError) { bpm 0 }.message
      assert_includes message, "テンポ"
      assert_includes message, "例：bpm 128"
    end
  end

  def test_beats_needs_a_count_above_0
    error = assert_raises(ArgumentError) { beats(0) }
    assert_includes error.message, "beats(4)"
    assert_raises(ArgumentError) { beats(-1) }
    assert_raises(ArgumentError) { beat(-0.5) }
    assert_includes assert_raises(TypeError) { beats("2") }.message, "beats(4)"
    in_language(:ja) { assert_includes assert_raises(ArgumentError) { beats(0) }.message, "拍の数" }
  end

  # (0..3).map { |i| star.spin(every: beats(4) / i) }: the text was only "Infinity".
  def test_beats_divided_by_nothing
    assert_equal %w[Infinity NaN], [(beats(4) / 0).inspect, (beats(4) * Float::NAN).inspect]
    assert_equal "spin needs a number for every, like spin(every: 4). You gave Infinity.",
                 assert_raises(TypeError) { star.spin(every: beats(4) / 0) }.message
  end

  def test_every_and_beats_together_teach
    error = assert_raises(ArgumentError) { circle.spin(every: 4, beats: 8) }
    assert_includes error.message, "spin(beats: 8)"
    assert_includes error.message, "not both"
    assert_includes assert_raises(ArgumentError) { circle.spin(8, beats: 4) }.message, "8 seconds and 4 beats"
    assert_includes assert_raises(ArgumentError) { circle.spin(every: beats(4), beats: 4) }.message, "2.0 seconds and 4 beats"
    assert_raises(ArgumentError) { circle.pulse(1, beats: 2) }
    assert_raises(ArgumentError) { circle.orbit(every: 2, beats: 4) }
    assert_raises(ArgumentError) { circle.shift_color(:navy, :gold, every: 2, beats: 4) }
    assert_raises(ArgumentError) { circle.animate(2, beats: 4) { |c, _t| c } }
    assert_raises(ArgumentError) { circle.animate(every: 2, beats: 4) { |c, _t| c } }
    in_language(:ja) do
      message = assert_raises(ArgumentError) { circle.spin(8, beats: 4) }.message
      assert_includes message, "どちらか一方"
      assert_includes message, "spin(beats: 8)"
    end
  end

  def test_beats_on_a_word_must_be_above_0
    WORDS.each do |name, word|
      # The message must be a String: minitest 6.1 takes anything else for
      # one more error class.
      assert_raises(ArgumentError, name.to_s) { word.call(circle, beats: 0) }
      assert_raises(TypeError, name.to_s) { word.call(circle, beats: "8") }
    end
    error = assert_raises(ArgumentError) { circle.pulse(beats: -1) }
    assert_includes error.message, "pulse(beats: 1)"
    in_language(:ja) { assert_includes assert_raises(ArgumentError) { circle.spin(beats: 0) }.message, "拍の数" }
  end

  # --- one sketch never passes its tempo on -----------------------------------

  def test_every_run_starts_at_120
    Asobi::Sketch.run("bpm 140\nshow circle.spin(beats: 4)\n")
    assert_in_delta 4 * 60 / 140.0, Asobi::Sketch.shown.thing.every, 1e-12
    Asobi::Sketch.run("show circle.spin(beats: 4)\n")
    assert_equal 2.0, Asobi::Sketch.shown.thing.every
    Asobi::Sketch.run("$asobi_tempo_seen = bpm\nshow circle\n")
    assert_equal 120.0, $asobi_tempo_seen
  end

  def test_every_evaluation_of_a_file_starts_at_120_too
    Dir.mktmpdir do |dir|
      fast = File.join(dir, "fast.rb")
      plain = File.join(dir, "plain.rb")
      File.write(fast, "bpm 150\nshow circle.pulse(beats: 1)\n")
      File.write(plain, "show circle.pulse(beats: 1)\n")
      assert_nil Asobi::Sketch.evaluate(fast)["error"]
      assert_equal 0.4, Asobi::Sketch.shown.thing.every
      first = Asobi::Sketch.evaluate(plain, preview: true)
      assert_nil first["error"]
      assert_equal 0.5, Asobi::Sketch.shown.thing.every
      assert_includes Asobi::Reel.json(first), '["word",{"is":"pulse","every":{"beats":1},' # words only: the whole reel at once
      assert_nil Asobi::Sketch.finish
    end
  end

  def test_forget_goes_back_to_120
    Asobi::Sketch.run("bpm 140\nshow circle\n")
    assert_equal 140.0, bpm, "after a run, its tempo stays (like what it showed) until the next run"
    Asobi::Sketch.forget
    assert_equal 120.0, bpm
  end

  def test_a_tempo_set_outside_a_sketch_does_not_reach_it
    bpm 90
    Asobi::Sketch.run("$asobi_tempo_seen = bpm\nshow circle\n")
    assert_equal 120.0, $asobi_tempo_seen
  end

  # A block runs when frames are made, which can be long after the sketch
  # ran (Sketch.finish, finish_some, the live view's builder thread): it
  # still sees the sketch's own tempo, and the tempo is put back after.
  SWING = "bpm 140\nshow star.animate(beats(4)) { |a, t| a.move(right: beats(1) * 10) }\n"

  def test_frames_made_later_keep_the_sketchs_tempo
    whole = Asobi::Sketch.run(SWING, name: "swing.rb")
    assert_nil whole["error"]
    assert_equal ["move", 4.286, 0], whole_frames(whole)[0][0][0].first(3) # 60 / 140 * 10, not 5
    assert_equal [103], frame_counts(whole) # 4 beats at 140 bpm: 1.714 seconds, 60 frames a second

    first = Asobi::Sketch.run(SWING, name: "swing.rb", preview: true)
    assert first["pending"]
    bpm 90 # say the tempo is something else by the time the rest is made
    assert_equal JSON.generate(whole), JSON.generate(Asobi::Sketch.finish)
    assert_equal 90.0, bpm, "finish puts the tempo back"
  end

  def test_frames_made_in_slices_keep_the_sketchs_tempo
    whole = Asobi::Sketch.run(SWING, name: "swing.rb")
    Asobi::Sketch.run(SWING, name: "swing.rb", preview: true)
    bpm 60
    slices = 0
    finished = nil
    while Asobi::Sketch.waiting?
      finished = Asobi::Sketch.finish_some(0)
      slices += 1
      assert_equal 60.0, bpm, "between slices the tempo is as it was"
    end
    assert_operator slices, :>, 1
    assert_equal JSON.generate(whole), JSON.generate(finished)
  end

  def test_frames_made_on_another_thread_keep_the_sketchs_tempo
    whole = Asobi::Sketch.run(SWING, name: "swing.rb")
    Asobi::Sketch.run(SWING, name: "swing.rb", preview: true)
    Asobi::Tempo.reset!
    builder = Thread.new do # as the live view's builder does
      reel = nil
      reel = Asobi::Sketch.finish_some(0.01) while Asobi::Sketch.waiting?
      reel
    end
    assert_equal JSON.generate(whole), JSON.generate(builder.value)
    assert_equal 120.0, bpm
  end

  def test_a_preview_is_made_at_the_sketchs_tempo_too
    first = Asobi::Sketch.run(SWING, name: "swing.rb", preview: true)
    assert_equal ["move", 4.286, 0], first["frames"][0][0][0].first(3)
    Asobi::Sketch.forget
    assert_nil Asobi::Sketch.finish
    assert_equal 120.0, bpm
  end

  # --- require "asobi/pure" ----------------------------------------------------

  def test_pure_has_the_tempo_words_and_leaves_ruby_alone
    lib = File.expand_path("../lib", __dir__)
    script = <<~RUBY
      require "asobi/pure"
      raise "Object changed" if Object.private_method_defined?(:bpm) || Object.private_method_defined?(:beats)
      raise "Integer changed" if 1.respond_to?(:bpm, true)
      raise "default" unless Asobi.bpm == 120.0 && Asobi.beats(4) == 2.0
      raise "set" unless Asobi.bpm(128) == 128.0 && Asobi.beat == 60 / 128.0
      raise "spin" unless Asobi.circle.spin(beats: 8).every == 3.75
      raise "motion" unless Asobi.motion(Asobi.beats(4)) { Asobi.circle }.every == 1.875
      begin
        Asobi.bpm(0)
        raise "no error"
      rescue ArgumentError => e
        raise e.message unless e.message.include?("bpm 128")
      end
      print "ok"
    RUBY
    out, err, status = capture3_utf8(RbConfig.ruby, "-I", lib, "-e", script)
    assert status.success?, err
    assert_equal "ok", out
  end

  private

  def flower = ellipse(width: 12, height: 32).move(up: 22).repeat(8).in_fan
end
