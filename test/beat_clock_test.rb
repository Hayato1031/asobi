# frozen_string_literal: true

require_relative "test_helper"
require "json"
require "asobi/osc_out"

# The clock of the beats in the browser (player.js, DESIGN.md section 19,
# 拍:時計): bpm on_osc("/beat") and bpm when_pressed("t") on pretend pages, by
# test/web/player-check.js (out.beat; its painter is a stub). What it paints by
# two clocks: clock_test.rb; the way of a hit from its socket to the page and
# of the loops back out: live_send_test.rb.
class BeatClockTest < Minitest::Test
  def beat
    @@beat ||= begin
      node = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
      skip "node is not installed" unless node
      out, err, status = capture3_utf8(node, File.expand_path("web/player-check.js", __dir__), File.expand_path("../lib/asobi/web/player.js", __dir__))
      assert status.success?, err
      JSON.parse(out)["beat"]
    end
  end

  # How far the line is from the truth at worst, 5 s after the first hit and
  # later (milliseconds), by how the hits come: 0 to 6 ms late unless said.
  WORST = { "exact" => 0.01, "steady" => 6, "loose" => 24, "tapped" => 50, "lost" => 8, "counted" => 8, "bar" => 8, "same" => 6,
            "slow" => 6, "fast" => 6, "ramp" => 15, "sudden" => 120, "stops" => 6, "clock" => 3, "clockRamp" => 5, "clockSudden" => 40 }.freeze
  SPEED = { "slow" => 60, "fast" => 200, "ramp" => 140, "sudden" => 150, "clockRamp" => 140, "clockSudden" => 150 }.freeze

  def test_the_line_stays_with_the_hits_and_never_goes_back
    line = beat["line"]
    WORST.each do |name, most|
      assert_operator line[name]["worst"], :<=, most, name
      assert_equal [0, 0], line[name].values_at("back", "jumps"), "#{name}: never back, never a jump"
      assert_in_delta SPEED.fetch(name, 128), line[name]["bpm"], name == "tapped" ? 3 : 0.8, name
    end
    assert_in_delta 40 * 128 / 60.0, line["lost"]["beat"], 0.1, "each lost hit is counted"
    assert_in_delta 40 * 128 / 60.0, line["bar"]["beat"], 0.1, "0 1 2 3 0 1 2 3: beats that go on"
    assert_in_delta 400, line["beyond"]["bpm"], 1e-9, "400 BPM at most"
  end

  # A tempo that drops to half is no beat lost each time, a slower one makes
  # the picture wait, not go back, and a tick from 0 is a new start: the
  # head of the bar is where the music says.
  def test_the_line_turns_with_the_music
    turns = beat["turns"]
    again = turns.delete("again")
    { "half" => 70, "half75" => 75, "taps" => 87, "halfTick" => 70, "slower" => 100, "slowerTick" => 100, "twice" => 120, "twiceTick" => 120,
      "slowStart" => 60, "slowest" => 20, "bar" => 100 }.each do |name, bpm|
      turn = turns.fetch(name)
      assert_in_delta bpm, turn["bpm"], 0.1, name
      assert_in_delta 0, turn["off"], 0.02, name
      assert_in_delta 0, turn["back"], 1e-9, "#{name}: never back"
    end
    again.each_with_index do |turn, i|
      assert_in_delta 128, turn["bpm"], 0.1, "stopped, and run again (#{i})"
      assert_in_delta 0, turn["off"], 0.02, "stopped, and run again (#{i}): at the head of the bar"
    end
  end

  # Numbers that say the place in the bar: 0 is on a multiple of 4, whatever happened at the bar's end.
  def test_the_head_of_the_bar_stays_where_the_numbers_say
    bars = beat["bars"]
    assert_equal [0, 1, 2, 3, 4, 5, 6, 7], bars["half"]["beats"].first(8)
    assert_equal [10, 11, 12, 13, 14, 15, 16], bars["half"]["beats"].last(7), "half the tempo from the head of a bar on: no hit was lost"
    assert_equal [11, 12, 12], bars["first"]["beats"].last(3), "at the end of the very first bar: the next one puts it right"
    assert_equal [6, 8, 9, 10, 11, 12, 13, 14, 16, 17, 18, 19], bars["lost"]["beats"].last(12), "the last hit of a bar lost, twice"
    assert_equal [12, 13, 14, 15], bars["again"]["beats"].last(4), "run again in the middle of a bar: right from the second bar on"
    assert_equal (0..17).to_a, bars["seven"]["beats"], "bars of 4 and 3 in turn"
    assert_equal [9, 10, 11, 12, 13, 15, 16, 17], bars["three"]["beats"].last(8), "bars of 3 from now on: on multiples of 3"
    assert_equal [60, 60, 120, 120, 120, 120], bars.values_at("half", "first", "lost", "again", "seven", "three").map { _1["bpm"].round(3) }
  end

  def test_a_number_far_ahead_is_another_place_in_the_music_not_a_tempo
    seeks = beat["seeks"]
    seeks["second"].each { |x| assert_equal [[0, 32, 33, 34].first(x["beats"].size), 120], [x["beats"], x["bpm"].round(3)], "the second hit" }
    assert_equal [[0, 1, 32, 33], 120], [seeks["third"]["beats"], seeks["third"]["bpm"].round(3)]
    assert_equal 240, seeks["fast"]["bpm"].round(3), "four beats a message, at twice the picture's own tempo"
  end

  # 150 BPM from outside, after a second at the 120 the picture starts with.
  def test_a_picture_is_on_the_beat_its_messages_say
    follow = beat["follow"]
    follow.each { |name, f| assert_equal [120, "/beat"], f["before"].values_at(0, 2), name }
    assert_in_delta 2.0, follow["timed"]["before"][1], 1e-9, "until then: 120, from 0"
    assert_operator follow["timed"]["worst"], :<, 0.01, "40 ms on their way: by the time they carry"
    assert_operator follow["untimed"]["worst"], :<, 0.01, "without a time: as they come"
    assert_in_delta 40, follow["late"]["worst"], 0.01
    assert_operator follow["ahead"]["worst"], :<, 0.01, "sent after now, says the page's clock: now"
    assert_in_delta 100, follow["far"]["worst"], 0.01, "a clock 5 s off: no more than 0.1 s of it"
    assert_in_delta 120, follow["numbered"]["beat"], 0.01, "100 is beat 100"
    f = follow["timed"]
    assert_in_delta 150, f["bpm"], 0.001
    assert_in_delta f["beat"] * 60 / 120, f["w"], 1e-9, "the painter's second clock: seconds at the picture's tempo"
    assert_in_delta 9.0, f["t"], 1e-9, "and the page's goes on as ever"
  end

  def test_without_a_hit_both_clocks_are_one
    alone = beat["alone"]
    t, w, bpm = alone["alone"]
    assert_equal t, w, "exactly: the pictures are as they were"
    assert_equal 120, bpm, "a number sent again to a new tab is no hit, nor is another address"
    assert alone["same"], "a picture without a tempo"
    assert_equal({ "beat" => nil, "keys" => [] }, alone["none"])
  end

  def test_it_goes_on_when_the_hits_stop_and_starts_again_where_they_say
    stops = beat["stops"]
    assert_in_delta 10, stops["bar"], 1e-6, "4 s at 150, counted 0 1 2 3 0 1 2 3 0 1"
    assert_in_delta 20, stops["on"], 1e-6, "4 s without one: at the last speed"
    assert_in_delta 150, stops["bpm"], 1e-6
    assert_in_delta 2.5, stops["again"], 1e-6, "0 after a rest: from 0"
  end

  def test_stopped_with_p_the_beat_stands_and_then_is_where_the_outside_is
    pause = beat["pause"]
    assert_equal pause["at"], pause["stood"]
    assert_in_delta pause["real"], pause["on"], 1e-6
    assert_in_delta pause["laterReal"], pause["later"], 1e-6
    assert_in_delta 11.0 - 3.1, pause["t"], 0.05, "the page's own clock goes on from where it stood"
    assert_in_delta 2.0, pause["alone"][0], 0.05
    assert_equal(*pause["alone"], "nothing from outside: the beat too")
  end

  def test_a_save_keeps_the_beat_of_the_same_signal
    save = beat["save"]
    assert_in_delta save["before"], save["kept"][0], 1e-9
    assert_in_delta 150, save["kept"][1], 1e-6
    assert_in_delta save["before"] * 60 / 90, save["w"], 0.01, "in seconds of the new tempo"
    assert_equal [90, "t"], save["other"].first(2), "another signal: from the picture's own tempo"
    assert_in_delta save["other"][3], save["other"][2], 1e-9
  end

  def test_tapped
    tap = beat["tap"]
    assert_in_delta 2.2, tap["one"][0], 1e-9, "the first is made good within a beat, not at once"
    assert_equal 120, tap["one"][1], "one tap, and the key held down, make no speed"
    assert_in_delta 150, tap["tapped"][1], 1e-6
    assert_in_delta 8, tap["tapped"][0], 1e-6, "the 4th tap was beat 5, 3 beats ago"
    assert_in_delta 144.5, tap["stood"][1], 0.5, "taps count while it stands: the last one came late"
    assert_in_delta 9.2, tap["stood"][0], 0.3
    assert_equal [true, true, false], tap["takes"], "T is the picture's key now"
    assert_equal 120, tap["nameless"], "a key without a name is not the tempo's"
  end

  # A beat twice as fast as the picture's tempo. What each react's parts in
  # seconds are at, and its parts in beats.
  def test_a_reaction_plays_by_both_clocks_and_ends_with_the_last
    r = beat["reacts"]
    r["click"].map { |seconds, beats,| [seconds.first(2), beats.first(2)] }.zip(
      [[[0.5, 0.5], [1, 1]], [[0.9, 0.9], [1.8, 1.8]], [[0, 1.1], [0, 2.2]], [[0, 1.4], [0, 2.8]], [[0, 0], [0, 0]]]
    ).each { |got, want| want.flatten.zip(got.flatten).each { |a, b| assert_in_delta a, b, 1e-6 } }
    hover = r["click"].map { |seconds, beats,| [seconds[3], beats[3]] }
    hover.each { |s, b| assert_in_delta s * 2, b, 1e-6, "while the pointer is there" }
    on, *off = r["on"], *r["off"]
    assert_in_delta 0.7, on[0][2], 1e-6
    assert_in_delta 1.4, on[1][2], 1e-6
    assert_equal %w[Infinity Infinity], [on[2][2], on[3][2]]
    assert_in_delta 0.7, off[0][2][2].to_f, 1e-6, "switched off there,"
    assert_in_delta 1.4, off[0][3][2], 1e-6, "in beats there,"
    assert_in_delta 1.8, off[0][1][2], 1e-6, "it goes to the end of its loops"
    assert_equal [0, 0], [off[1][0][2], off[1][1][2]], "and rests"
    again = r["again"]
    assert_in_delta 0.75, again[0][0], 1e-6
    assert_in_delta 0.2, again[2][0], 1e-6, "switched on again meanwhile: from the end of its loops"
    assert_in_delta 0.4, again[2][1], 1e-6
    assert_equal "Infinity", again[2][2]
    [0.96, 0.1, 0.3].zip(r["beats"]) { |a, b| assert_in_delta a, b, 1e-6, "in beats: 50 and 150 ms into the next round, at twice the page's speed" }
  end

  def test_l_and_state_tell_the_tempo_and_the_keys
    meter = beat["meter"]
    assert_equal "● 120 BPM ← /beat", meter["first"].first, "the lamp: on for the first fifth of each beat"
    assert_equal "○ /beat", meter["first"].last
    assert_equal "○ 120 BPM ← /beat", meter["dark"].first
    assert_equal "○ 150 BPM ← /beat", meter["row"]
    assert_equal [["1", true], ["k", nil]], meter["keys"], "a switch: on or off"
    assert_equal [["● 128 BPM ← t"], ["● 128 BPM"], ["● 128 BPM ← MIDI clock", "MIDI needs https and Chrome, Edge or Firefox"]],
                 meter.values_at("tap", "plain", "clock"), "(this page has no MIDI: midi_player_test.rb)"
    states = beat["states"]
    assert_equal({ "beat" => nil, "keys" => [] }, states["nothing"], "no picture yet")
    assert_equal({ "bpm" => 100, "beat" => 0, "from" => "t", "keys" => [["t", nil]] }, states["tap"])
  end

  def test_what_is_sent_goes_with_the_beat
    sends = beat["sends"]
    assert_nil sends["before"], "no hit yet: by the page's clock"
    assert_in_delta sends["w"], sends["now"][0], 1e-9
    assert_in_delta 1.25, sends["now"][1], 1e-6, "150 at a tempo of 120"
  end

  # While the picture is made good within one beat it runs faster, or slower, and so does what Ruby
  # sends: told of a changed speed at once and of the rest each second (live.html), a message a beat
  # (0.5 s at 120) goes when the picture comes to the beat.
  def test_what_is_sent_is_on_the_beat_while_the_picture_is_made_good
    beat["sends"]["all"].each do |frames|
      table = Asobi::OSC::Timetable.new
      table.change({ "loops" => [[0.5, [[0, ["step"].pack("m0")]], true]] }, 0)
      speed = told = nil
      sent, shown = [], []
      frames.map { |ms, clock, now| [ms / 1000.0, clock, now] }.each_cons(2) do |(t, clock, now), (upto, later, _)|
        assert_operator now, :>=, 1e-6, "0 is no speed (live.rb), even where the picture waits for the beat"
        if now != speed || t - told >= 1
          table.change({ "zero" => 0, "beat" => [t - (clock / now), now] }, t)
          speed, told = now, t
        end
        ((t * 1000).ceil...(upto * 1000).ceil).each { |ms| sent.concat([ms] * table.due(ms / 1000.0).size) }
        shown << (upto * 1000) if (later * 2).floor > (clock * 2).floor # the frame that shows the beat
      end
      assert_operator shown.size, :>, 12
      sent.shift if sent[0] < frames[0][0] + 100 # what began a moment before the first hit
      assert_equal shown.size, sent.size
      sent.zip(shown) { |a, b| assert_in_delta b, a, 35, "two frames at most from the picture" }
    end
  end

  def test_two_windows_are_on_the_same_beat
    w = beat["windows"]
    assert_operator w["together"]["frames"], :>, 850
    assert_operator w["together"]["worst"], :<, 1e-5, "clocks, reactions and where they were switched off"
    assert_in_delta w["last"] + 100 / 3600.0, w["gone"], 1e-3, "the hand has closed: on from there"
    assert_in_delta 100, w["later"]["bpm"], 1e-3, "by the hits it hears itself"
    assert_in_delta 0, w["later"]["off"], 1e-3
  end

  def test_a_message_of_another_shape_is_dropped
    m = beat["messages"]
    assert_equal [true] * 4, m["good"]
    assert_equal [false], m["bad"].uniq
    assert_equal 18, m["bad"].size
    assert m["unchanged"]
    assert_in_delta 150, m["at"][0], 1e-9
    assert_in_delta 9, m["at"][1], 1e-9
  end
end
