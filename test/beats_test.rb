# frozen_string_literal: true

require_relative "test_helper"
require "json"
require "rbconfig"
require "tmpdir"

# Beats that know they are beats, and a tempo that comes from outside
# (DESIGN.md section 19). bpm and beats at a tempo of their own: tempo_test.rb.
# The clock that follows the beats in the browser: beat_clock_test.rb.
class BeatsTest < Minitest::Test
  def setup
    super
    Asobi::Sketch.forget
  end

  def teardown = Asobi::Sketch.forget

  def reel(code, **)
    made = Asobi::Sketch.run(code, **)
    assert_nil made["error"], code
    JSON.parse(Asobi::Reel.json(made))
  end

  def told(code) = Asobi::Sketch.run(code)["error"]

  # Every ["word", ...] and ["frames", ...] in +node+: how long its loop is, and
  # its delay and peak.
  def loops_in(node)
    return [] unless node.is_a?(Array)

    own = case node.first
          when "word" then [node[1].values_at("every", "delay", "peak")]
          when "frames" then [[node[2], node[3], nil]]
          else []
          end
    own + node.flat_map { loops_in(_1) }
  end

  # --- beats(n): seconds that know their beats --------------------------------

  def test_beats_stay_beats_where_they_are_counted
    bpm 128
    four = beats(4)
    { four => 4, four * 2 => 8, 2 * four => 8, four / 2 => 2, four / 8 => 0.5, four * 0.5 => 2, four + beats(1) => 5,
      four - beats(1) => 3, beats(1) - four => -3, -four => -4, +four => 4, (-four).abs => 4, [beats(1), beats(2)].sum => 3,
      four * Rational(1, 3) => Rational(4, 3), four.quo(2) => 2, four.fdiv(2) => 2 }.each do |made, count|
      assert_kind_of Asobi::Beats, made
      assert_equal count, made.count
      assert_equal 128.0, made.bpm
      assert_in_delta count * 60 / 128.0, made.to_f, 1e-12
    end
    assert_equal "beats(4)", four.inspect
    assert_equal "beats(0.5)", (four / 8).inspect
  end

  # As with the Floats they are: anything between the two, not 0.5 or 1.5.
  def test_a_random_length_between_two_beats
    [beats(1)..beats(4), beats(1)...beats(4)].each do |range|
      seconds = (range.begin.to_f..range.end.to_f)
      seconds = (seconds.begin...seconds.end) if range.exclude_end?
      ours, floats = Random.new(7), Random.new(7)
      20.times { assert_equal floats.rand(seconds), ours.rand(range).to_f }
      assert_operator Array.new(20) { rand(range).to_f }.uniq.size, :>, 10
    end
    ours, floats = Random.new(7), Random.new(7)
    assert_equal Random.random_number(1.0..1.0), Random.random_number(beats(2)..beats(2))
    assert_equal floats.random_number(0.5..2.0), ours.random_number(beats(1)..beats(4))
  end

  # From one to another is a number like any other.
  def test_the_difference_of_two_lengths
    three = beats(4) - beats(1)
    assert_equal [1.5, "beats(3)", 1], [three.to_f, three.inspect, three.to_i]
    assert_equal 3, reel("show circle.spin(every: beats(4) - beats(1))").dig("scene", 1, "every", "beats")
    assert_equal Time.at(1.5), Time.at(0) + three
    assert_equal Time.at(8.5), Time.at(10) - three
    assert_equal [20, "abab", [1], 1], [[10, 20, 30][three], "ab" * (beats(6) - beats(2)), [1, 2].first(three), Integer(three)]
    assert_equal three, Marshal.load(Marshal.dump(three))
  end

  # The same beats are the same number, however they were counted.
  def test_counting_beats_loses_nothing
    [90, 97, 100, 133.3].each do |tempo|
      bpm tempo
      assert_equal beats(1), Array.new(10) { beats(0.1) }.sum
      assert_equal beats(1), beats(1) / 3 * 3
      assert_equal beats(1), beats(1 / 3.0) * 3
      assert_equal beats(3), beats(1) * 3
      assert_equal 0, beats(3) - beats(2) - beats(1)
      assert_equal 0, beats(3) - 3 * beats(1)
      assert_equal 0, beats(0.3) - beats(0.2) - beats(0.1)
      assert_equal [3.0, 40.0, 16.0], [beats(3) / beats(1), beats(4) / beats(0.1), beats(4).to_f / beats(0.25)]
    end
    walk = (1..2000).reduce(beats(1)) { |beat, i| beat * (1 + 0.1 / i) }
    assert_operator walk.count.to_r.denominator.bit_length, :<, 1100, "and the fractions do not grow"
  end

  # A sequence of beats has its last one, at any tempo, as with Floats.
  def test_steps_of_beats_reach_the_end
    [60, 90, 97, 100, 110, 125, 128, 140, 150, 174, 133.3].each do |tempo|
      bpm tempo
      { 0.25 => 17, 1 => 5, 1 / 3.0 => 13, 0.1 => 41, 1 / 6r => 25 }.each do |count, size|
        step = beats(count)
        want = Array.new(size) { _1 * step.to_f }
        block = []
        (0..beats(4)).step(step) { block << _1 }
        [(0..beats(4)).step(step).to_a, 0.step(beats(4), step).to_a, block].each do |steps|
          assert_equal size, steps.size, "#{count} at #{tempo}"
          steps.zip(want) { |made, seconds| assert_in_delta seconds, made, 1e-12 }
        end
        assert_equal size, (0..beats(4)).step(step).size
        assert_equal size - 1, (0...beats(4)).step(step).to_a.size
        assert_equal beats(4), (0..beats(4)).step(step).last
        assert_equal size, (beats(1)..beats(5)).step(step).to_a.size
        assert_equal size, (0..beats(4).to_f.rationalize(Rational(1, 10**12))).step(step).to_a.size
      end
    end
  end

  # What Ruby hands to another Ractor works there too.
  def test_beats_in_another_ractor
    script = <<~RUBY
      Warning[:experimental] = false
      ractor = Ractor.new(Asobi.beats(4)) { |four| [four.real?, four < 3, four + 1, 2 * four, four / four, four - four / 4, four.round, four % 0.75] }
      print (ractor.respond_to?(:value) ? ractor.value : ractor.take).inspect
    RUBY
    out, err, status = capture3_utf8(RbConfig.ruby, "-I", File.expand_path("../lib", __dir__), "-r", "asobi/pure", "-e", script)
    assert status.success?, err
    assert_equal "[true, true, 3.0, beats(8), 1.0, beats(3), 2, 0.5]", out
  end

  def test_beats_as_the_ends_of_what_a_message_carries
    assert_equal by(:osc, "/a", in: 0..4.0), by(:osc, "/a", in: 0..beats(8))
  end

  def test_beats_of_two_tempos_add_up_in_seconds
    slow = beats(1) # half a second at 120
    bpm 60
    both = beats(1) + slow
    assert_equal [1.5, 60.0, 1.5], [both.count, both.bpm, both.to_f]
  end

  def test_everything_else_is_the_seconds_float_as_before
    bpm 128
    beat = beats(1)
    float = 60 / 128.0
    { beat + 1 => float + 1, 1 + beat => 1 + float, 1 - beat => 1 - float, 1.5 - beat => 1.5 - float, beat - 0.1 => float - 0.1,
      3 / beat => 3 / float, beats(4) / beat => 4.0, beat * beat => float * float, beat**2 => float**2, 2**beat => 2**float,
      beat % 0.2 => float % 0.2, 1 % beat => 1 % float, beat.round(2) => 0.47, beat.floor(1) => 0.4, beat.ceil => 1, beat.to_i => 0,
      Math.sin(beat) => Math.sin(float), Float(beat) => float, beat.divmod(0.2) => float.divmod(0.2), beat.clamp(0, 0.1) => 0.1,
      [1, beat, 0.2].min => 0.2, [0.1, beat].max => float, (0..1).step(beat).to_a => (0..1).step(float).to_a,
      Rational(1, 2) + beat => 0.5 + float, 0.0 + beat => float }.each do |made, seconds|
      refute_instance_of Asobi::Beats, made, seconds.inspect
      assert_equal seconds, made
    end
    assert_equal float, beat
    assert float == beat && beat == float && beat.eql?(float) && beat.equal?(beat)
    assert_equal [0, 1, -1, nil], [beat <=> float, beat <=> 0.1, 0.1 <=> beat, beat <=> "x"]
    assert beat < 1 && beat > 0 && 1 > beat && beat.between?(0, 1) && beat.positive? && !beat.zero? && beat.finite?
    assert_equal :found, { float => :found }[beat]
    assert_equal ["0.46875", "0.47 0", "0.46875"], ["#{beat}", format("%.2f %d", beat, beat), beat.to_s]
    assert_equal "[0.46875]", JSON.generate([beat])
    assert_equal [beat, 1, 128.0], Marshal.load(Marshal.dump(beat)).then { [_1, _1.count, _1.bpm] }
    assert_kind_of Numeric, beat
    assert_raises(TypeError) { beat + nil }
    assert_raises(TypeError) { beat * "2" }
    assert_raises(NoMethodError) { beat.spin }
    assert_equal beat, Ractor.make_shareable(beat)
  end

  # Every place that takes seconds, a size or a number takes beats as it did.
  def test_beats_go_wherever_a_number_goes
    bpm 90
    was, now = [->(count) { count * 60.0 / 90 }, ->(count) { beats(count) }].map do |beats|
      dots = circle(3).repeat(6).in_row
      [circle(beats[4]), square(beats[2]).move(right: beats[3], up: 1 + beats[2]).rotate(beats[8]).scale(beats[1]),
       circle.repeat(3) { |i| circle(beats[i + 1]) }, [beats[4], beats[1]].to_art, circle.stroke(:navy, width: beats[1]),
       dots.pulse(every: 2).one_by_one(gap: beats[0.25]).at(beats[2]), dots.spin(every: 3).trail(3, gap: beats[0.5]).at(1),
       star.spin(every: 4).at(beats[1]), star.animate(beats[4]) { |s, t| s.rotate(t * 90 + beats[1]) }.at(0.3),
       star.spin(every: 2).frames(fps: beats[9]).size, circle(noise(beats[3], 0.2) * 9), circle.fade(from: beats[0.5]).at(0.2)]
    end
    assert_equal was.map(&:inspect), now.map(&:inspect)
  end

  # --- a motion in beats ------------------------------------------------------

  def test_a_loop_in_beats_is_written_in_beats
    [["show star.spin(beats: 8)", 8], ["show star.spin(every: beats(8))", 8], ["show star.spin(beats(2) * 4)", 8],
     ["show star.pulse(beats: 0.5)", 0.5], ["show star.animate(beats(4)) { |s, t| s.rotate(t * 9) }", 4],
     ["show Asobi.motion(beats(3)) { |t| circle(t + 1) }", 3], ["show star.sway(beats: Rational(1, 4))", 0.25]].each do |code, count|
      made = reel("bpm 128\n#{code}")
      assert_equal({ "bpm" => 128 }, made["tempo"], code)
      assert_equal [{ "beats" => count }], loops_in(made["scene"]).map(&:first), code
    end
    ["show star.spin(every: 2)", "show star.spin(every: beats(8) + 0)", "show star", "show circle(beats(4))"].each do |code|
      refute_includes reel("bpm 128\n#{code}"), "tempo", code
    end
  end

  def test_what_goes_with_a_loop_in_beats_is_in_beats_too
    waves = reel("bpm 128\nshow circle.repeat(4).in_row.pulse(beats: 2).one_by_one")
    assert_equal [nil, 0.5, 1, 1.5].map { [{ "beats" => 2 }, _1] }, loops_in(waves["scene"]).map { _1.first(2) }.sort_by { _1[1] || 0 }
    # (a gap in seconds is so many beats at the tempo it was written at)
    gap = reel("bpm 120\nshow circle.repeat(2).in_row.pulse(beats: 2).one_by_one(0.125)")
    assert_includes loops_in(gap["scene"]).map { _1[1] }, 0.25
    peak = reel("bpm 100\nshow star.pulse(beats: 2).by(:mouse_x)")
    assert_equal [{ "beats" => 2 }, 1], loops_in(peak["scene"]).first.values_at(0, 2)
    seconds = reel("show circle.repeat(2).in_row.pulse(every: 1).one_by_one(gap: beats(0.5))")
    assert_equal [1, 1], loops_in(seconds["scene"]).map(&:first), "a loop in seconds stays in seconds"
    refute_includes seconds, "tempo"
  end

  # A wave over many lines: four beats from the first to the last, at any
  # tempo, so an outside beat hurries the gaps with the loops.
  def test_a_gap_of_beats_shared_out_stays_in_beats
    wave = "show line.repeat(32).in_column.animate(beats: 1) { |l, t| l.scale(1 + t) }.one_by_one(gap: beats(4) / 32)"
    [["bpm 120", { "bpm" => 120 }], ["bpm 97", { "bpm" => 97 }],
     ['bpm on_osc("/beat"), start: 128', { "bpm" => 128, "osc" => "/beat" }]].each do |tempo, written|
      made = reel("#{tempo}\n#{wave}")
      assert_equal written, made["tempo"]
      every, delays = loops_in(made["scene"]).map { _1.first(2) }.transpose
      assert_equal [{ "beats" => 1 }], every.uniq, tempo
      assert_equal Array.new(32) { _1 * 0.125 }, delays.map { _1.round(9) }.sort, tempo
    end
  end

  # What the browser counts back (beats * 60 / bpm) is the very Float it was.
  def test_beats_come_back_as_the_same_seconds
    [60, 87.5, 99, 120, 128, 133.3, 140, 174, 200.1].each do |tempo|
      [0.25, 1, 3, 7, 8, 16, 1 / 3r].each do |count|
        made = reel("bpm #{tempo}\nshow circle.repeat(7).in_row.pulse(beats: #{count}r).one_by_one".sub(/\(.\/.\)r/) { "#{count.inspect})" })
        seconds = count.to_f * 60 / tempo
        back = ->(beats) { beats.to_f * 60 / made["tempo"]["bpm"] }
        delays = loops_in(made["scene"]).map do |every, delay|
          assert_equal seconds, back[every["beats"]], "#{count} at #{tempo}"
          back[delay || 0]
        end
        7.times { |i| assert(delays.any? { (_1 - (i * seconds / 7)).abs < 1e-12 }, "#{count} at #{tempo}: #{i}") }
      end
    end
  end

  # One tempo in a reel: the last one. What was written at another lasts as long as it did.
  def test_a_tempo_changed_midway_keeps_every_motion_as_long
    made = reel("bpm 128\na = circle.pulse(beats: 1)\nbpm 100\nshow a + star.spin(beats: 8) + star.sway(every: 2)")
    assert_equal({ "bpm" => 100 }, made["tempo"])
    assert_equal [{ "beats" => 0.78125 }, { "beats" => 8 }, 2], loops_in(made["scene"]).map(&:first)
    assert_equal 60 / 128.0, 0.78125 * 60 / 100
  end

  def test_beats_and_seconds_in_one_motion_block_are_told_apart
    both = reel("show star.spin(beats: 4) + star.move(right: 90).spin(every: 2)")
    assert_equal [{ "beats" => 4 }, 2], loops_in(both["scene"]).map(&:first)
    assert_equal({ "bpm" => 120 }, both["tempo"])
    over = reel("show star.spin(beats: 4).pulse(every: 2)")
    assert_equal [{ "beats" => 4 }, 2].to_set, loops_in(over["scene"]).to_set(&:first)
    # (one row of frames has one clock, whichever was drawn first)
    pair = ["star.spin(every: 2)", "Asobi.motion(beats(2)) { circle }"]
    [pair, pair.reverse].each do |parts|
      baked = reel("show (#{parts.join(" + ")}).pulse(beats: 4).one_by_one")
      assert_equal [2], loops_in(baked["scene"]).map(&:first), parts.first
    end
  end

  # --- a tempo from outside -----------------------------------------------------

  def test_bpm_takes_what_happens_on_each_beat
    assert_equal 120.0, bpm(on_osc("/beat"))
    assert_equal 120.0, bpm
    assert_equal 0.5, beats(1)
    assert_equal 128.0, bpm(on_osc("/beat"), start: 128)
    assert_instance_of Float, bpm
    assert_equal 60 / 128.0, beats(1)
    assert_equal 90.5, bpm(when_pressed("t"), start: 90.5)
    assert_equal ["key", "t"], Asobi::Tempo.signal
    assert_equal 100.0, bpm(100)
    assert_nil Asobi::Tempo.signal, "the last bpm is the one"
    bpm on_osc("/beat")
    Asobi::Sketch.run("show circle")
    assert_nil Asobi::Tempo.signal, "a run starts with none"
  end

  def test_the_reel_says_where_the_beats_come_from
    osc = reel("bpm on_osc(\"/beat\"), start: 128\nshow star.spin(beats: 8)")
    assert_equal({ "bpm" => 128, "osc" => "/beat" }, osc["tempo"])
    assert_equal({ "osc" => ["/beat"] }, osc["values"])
    assert_operator osc.keys.index("tempo"), :<, osc.keys.index("scene")
    both = reel("bpm on_osc(\"/beat\")\nshow star.pulse(beats: 1).by(:osc, \"/amp\") + circle.pulse.when_osc(\"/beat\")" \
                .sub(".when_osc(\"/beat\")", ".on_osc(\"/beat\")"))
    assert_equal ["/amp", "/beat"], both["values"]["osc"].sort
    key = reel("bpm when_pressed(\"t\")\nshow star.spin(every: 2)")
    assert_equal({ "bpm" => 120, "key" => "t" }, key["tempo"], "also with nothing in beats: its tempo shows in L")
    refute_includes key, "values"
  end

  def test_an_address_of_the_tempo_counts_as_one_of_16
    many = ->(count) { "bpm on_osc(\"/beat\")\nshow (1..#{count}).map { |i| circle(3).fade(from: 0).by(:osc, \"/a\#{i}\") }" }
    assert_equal 16, reel(many[15])["values"]["osc"].size
    assert_includes told(many[16]), "16"
  end

  # A preview, the frames made later and the reel made at once say the same.
  def test_frames_made_later_keep_the_signal
    code = "bpm on_osc(\"/beat\"), start: 140\nshow star.animate(beats(4)) { |s, t| s.rotate(t * 90).move(right: beats(1)) }"
    whole = reel(code)
    first = Asobi::Sketch.run(code, preview: true)
    assert first["pending"]
    assert_equal whole["tempo"], JSON.parse(Asobi::Reel.json(first))["tempo"]
    bpm 90
    finished = Asobi::Sketch.finish_some(0.001) until finished
    assert_equal whole, JSON.parse(Asobi::Reel.json(finished))
    assert_equal [90.0, nil], [bpm, Asobi::Tempo.signal]
  end

  # --- mistakes teach -----------------------------------------------------------

  def test_what_is_no_beat_teaches_the_three_that_are
    hits = ['bpm on_osc("/beat")', "bpm on_midi(:clock)", 'bpm when_pressed("t")']
    ["by(:slider, :tempo)", "by(:slider, :tempo) * 100 + 60", "by(:mouse_x)", "on_osc(\"/beat\") * 2", "by(:osc, \"/tempo\")",
     "when_pressed(\"t\", toggle: true)", "by(:music, :low)"].each do |value|
      error = told("bpm #{value}\nshow star")
      assert_includes error, "happens once on every beat", value
      hits.each { assert_includes error, _1, value }
      in_language(:ja) { assert_includes told("bpm #{value}\nshow star"), "1拍ごとに1回起きるもの", value }
    end
    ["on_beat", "on_beat(:music)", "on_beat * 2"].each do |value|
      error = told("bpm #{value}\nshow star")
      assert_includes error, "a kick is not always a beat", value
      hits.each { assert_includes error, _1, value }
      in_language(:ja) { assert_includes told("bpm #{value}\nshow star"), "拍とは限らない", value }
    end
  end

  def test_start_goes_with_what_brings_the_beats
    ["bpm 128, start: 100", "bpm start: 100"].each do |code|
      error = told("#{code}\nshow star")
      assert_includes error, 'bpm on_osc("/beat"), start: 128'
      assert_includes error, "You gave #{code}"
      in_language(:ja) { assert_includes told("#{code}\nshow star"), "外から最初の拍が来るまでのテンポ" }
    end
    ["0", "-3", "\"fast\"", ":x", "Float::NAN", "Float::INFINITY", "[1]"].each do |start|
      error = told("bpm on_osc(\"/beat\"), start: #{start}\nshow star")
      assert_includes error, "start: needs a tempo above 0", start
      in_language(:ja) { assert_includes told("bpm on_osc(\"/beat\"), start: #{start}\nshow star"), "start: には 0 より大きいテンポ" }
    end
  end

  # A number that is above 0, and 0 as the Float that the reel would write
  # (or beats that take each other away): the browser refuses such a picture.
  def test_a_length_that_is_nothing_teaches
    nothing = { "beats(3) - beats(2) - beats(1)" => "beats(0)", "beats(3) - 3 * beat" => "beats(0)", "beats(0.3) - beats(0.2) - beats(0.1)" => "beats(0)",
                "1r / 10**400" => "(1/1000" }
    nothing.each do |every, got|
      ["star.spin(every: #{every})", "star.animate(#{every}) { |s, _t| s }", "Asobi.motion(#{every}) { star }"].each do |code|
        error = told("bpm 90\nshow #{code}")
        assert_includes error, "more than 0 seconds", code
        assert_includes error, "You gave #{got}", code
      end
      assert_nil told("bpm 90\nshow star.repeat(3).in_row.pulse(beats: 1).one_by_one(gap: #{every})"), "a gap may be nothing"
    end
    assert_includes told("show star.spin(beats: 1r / 10**400)"), "spin needs beats to be more than 0 beats"
    assert_includes told("show star.spin(every: beats(1r / 10**400))"), "beats needs count to be more than 0 beats"
    assert_includes told("bpm 1r / 10**400"), "bpm needs a tempo above 0"
    assert_includes told("bpm 10**400"), "bpm needs a tempo above 0"
    assert_includes told("bpm on_midi(:clock), start: 1r / 10**400"), "start: needs a tempo above 0"
    in_language(:ja) { assert_includes told("show star.spin(every: beats(2) - beats(1) * 2)"), "beats(0)" }
  end

  def test_beats_from_outside_play_on_the_canvas_only
    error = told("bpm on_osc(\"/beat\")\nshow star.spin(beats: 2), renderer: :svg")
    assert_includes error, "beats from outside"
    in_language(:ja) { assert_includes told("bpm when_pressed(\"t\")\nshow star.spin(beats: 2), renderer: :svg"), "外から来る拍" }
    assert_nil told("bpm on_osc(\"/beat\")\nshow star.spin(every: 2), renderer: :svg"), "nothing there is in beats"
    assert_nil told("bpm 128\nshow star.spin(beats: 2), renderer: :svg")
  end
end
