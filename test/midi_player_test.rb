# frozen_string_literal: true

require_relative "test_helper"
require "json"

# MIDI in the browser (player.js, DESIGN.md section 19, Web MIDI) on pretend
# pages with a stand-in for navigator.requestMIDIAccess, by
# test/web/player-check.js (out.midi). The words and the reel: midi_test.rb.
class MidiPlayerTest < Minitest::Test
  HALF = 64 / 127.0
  FIRST = "click to connect MIDI"

  def midi
    @@midi ||= begin
      node = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
      skip "node is not installed" unless node
      out, err, status = capture3_utf8(node, File.expand_path("web/player-check.js", __dir__), File.expand_path("../lib/asobi/web/player.js", __dir__))
      assert status.success?, err
      JSON.parse(out)["midi"]
    end
  end

  def assert_near(expected, actual, message = nil)
    assert_equal expected.size, actual.size, message
    expected.zip(actual) { |e, a| assert_in_delta e, a, 1e-6, "#{message}: #{actual}" }
  end

  # cc:21, cc:21@2, note:36, note:36@2, pitch, pitch@2
  def test_a_knob_a_key_and_the_pitch_on_one_channel_and_on_any
    v = midi["values"]
    assert_near [0] * 6, v["rest"], "not touched yet"
    assert_near [1, 0], v["cc"].first(2), "channel 1"
    assert_near [0, 0], v["cc2"].first(2), "channel 2 now: any channel, the last"
    assert_equal v["cc2"], v["ccOther"], "another knob"
    assert_near [HALF, HALF], v["half"].first(2)
    assert_near [1, 0, 36 / 127.0, 0], v["on"].drop(2)
    assert_near [1, HALF, 36 / 127.0, 36 / 127.0], v["on2"].drop(2), "held twice: the harder"
    assert_near [HALF, HALF], v["off"][2, 2], "up on channel 1, still down on 2"
    assert_near [0, 0, 36 / 127.0, 36 / 127.0], v["off2"].drop(2), "a strength of 0 is up; the pitch stays"
    assert_near [0, 0, 1, 1], v["high"].drop(2)
    assert_equal v["high"], v["offKeeps"]
  end

  # note:36 (hit), note:* (hit), then the motions note:36, note:*, note:36@10,
  # cc:41, and cc:41 (hit); 0.25 s after each.
  def test_a_pad_starts_its_motion_and_any_pad_the_one_of_any
    m = midi["moments"]
    assert_near [0.25, 0.25, 0.25, 0.25, 0, 0, 0], m["pad"], "however softly"
    assert_equal 1, m["sounds"], "its sound"
    assert_near [0, 0.25, 0, 0.25, 0, 0, 0], m["other"]
    assert_near [0.25, 0.25, 0.25, 0.25, 0.25, 0, 0], m["ten"], "on channel 10"
    assert_near [0] * 7, m["off"], "up: nothing"
    assert_near [0] * 7, m["zero"], "a strength of 0: up"
    assert_near [0.09, 0.09, 0.35, 0.35, 0, 0, 0], m["late"], "from when it was played, not when it came"
    assert_equal [[0.25, 0.25], [0, 0], [0, 0], [0.25, 0.25]], m["button"], "a button that sends CC: each time it goes up past 64"
    assert_equal [0.25, 0.25], m["otherChannel"]
  end

  def test_a_pad_is_a_switch
    t = midi["toggle"]
    assert_equal [[0.25, 0.5], [1.5, 1]], t["on"]
    assert_equal [1.75, 1, 0.25], t["saved"], "a new motion on a switch that is on starts"
    assert_equal [2, 1, 0.5], t["held"], "let go: still on"
    assert_near [2.35, 0.5, 0.85], t["off"][0], "to the end of the round"
    assert_equal [0, 0, 0], t["off"][1]
  end

  def test_what_is_not_a_message_is_dropped
    bad = midi["bad"]
    assert_equal [], bad["threw"], "of #{bad["count"]}"
    assert bad["unchanged"], "nothing moved"
    assert bad["row"], "nor is it told by L"
    assert_equal 120, bad["beat"]
    assert_equal [0.25] * 3, bad["times"], "no time, or one to come: now"
  end

  # It asks at a click, once; where it was allowed before, by itself.
  def test_it_connects_at_a_click_or_by_itself
    c = midi["connect"]
    { "granted" => ["", [nil]], "prompt" => [FIRST, []], "click" => [FIRST, [nil]], "twice" => [FIRST, [nil]], "key" => [FIRST, [nil]],
      "cannotSay" => [FIRST, [nil]], "again" => [FIRST, [nil]], "stage" => ["", []], "allowed" => ["", [nil]] }.each do |name, (first, asked)|
      assert_equal [first, asked], c[name].values_at("first", "asked"), "#{name}: (nil: without options, so no SysEx)"
    end
    assert_equal [FIRST, FIRST, 0], c["prompt"].values_at("then", "later", "value"), "until the click"
    %w[granted click twice key cannotSay again allowed].each { assert_equal ["", "", 1], c[_1].values_at("then", "later", "value"), _1 }
    assert_equal ["MIDI: Knobs", "○ cc 21 1.00"], c["click"]["rows"]
    assert_equal [[], 0], midi["asked"]["none"], "a picture without MIDI asks nothing"
    assert_equal [nil], midi["asked"]["clock"], "one that follows a clock does"
    assert_equal [[nil], [1, 1], 2, 0], midi["asked"].values_at("two", "both", "heard", "after"), "one connection for the page"
  end

  # The picture plays on; the reason is said for 6 s, and by L as long as it is so.
  def test_why_it_cannot
    c = midi["connect"]
    { "refused" => "MIDI is blocked: allow it in the site settings", "denied" => "MIDI is blocked: allow it in the site settings",
      "none" => "MIDI needs https and Chrome, Edge or Firefox", "noDevice" => "no MIDI device: plug one in",
      "ja" => "MIDI は https の Chrome・Edge・Firefox で" }.each do |name, why|
      assert_equal [why, "", 0], c[name].values_at("then", "later", "value"), name
      assert_equal why, c[name]["rows"][0], "#{name}: L"
    end
    assert_equal "クリックで MIDI につなぎます", c["jaPrompt"]["first"]
    %w[stage stageNone].each { assert_equal ["", ""], c[_1].values_at("first", "then"), "#{_1}: nothing over the picture" }
  end

  def test_plugged_in_and_out
    p = midi["plugs"]
    none = "no MIDI device: plug one in"
    assert_equal [none, "MIDI: Pads", none, "MIDI: Pads, Knobs"], p["rows"]
    assert_equal [none, ""], p["says"], "the note goes as soon as one is there, not after its 6 s"
    assert_equal [[1, 1], [0, 1], [1, 1]], p.values_at("held", "gone", "back"), "its key is up, its knob where it was"
    assert_equal [[1, 1], [1, 1]], p.values_at("more", "less"), "another device comes and goes: the pad is still held"
    assert_equal 1, p["hits"], "back again: heard once"
  end

  # Device A holds note 36 on channel 1 at 127, B on channel 1 or 2 at 64. A value each: any channel, 1, 2.
  def test_a_key_held_on_two_devices_is_as_hard_as_on_the_hardest_still_there
    half = 0.503937008
    [[[1, 1, 0], [half, half, 0], [0, 0, 0]], [[1, 1, half], [half, 0, half], [0, 0, 0]]].zip(midi["held"], [[1, 1, 0], [1, 1, 0]]) do |(both, only_b, none), seen, only_a|
      assert_equal [both, only_a, both], seen[0..2], "B unplugged, and in again"
      assert_equal [only_b, both], seen[3..4], "A unplugged, and in again"
      assert_equal [only_b, none], seen[5..6], "let go on A, then on B"
    end
  end

  def test_stopped_with_p_a_knob_works_and_a_pad_starts_nothing
    pause = midi["pause"]
    assert_equal [1, 0, 0], pause["stood"]
    assert pause["still"], "drawn once for it"
    assert_equal [1, 0, 0], pause["on"], "nor when it goes on"
  end

  # The knob you turn says its number, also one the picture does not use.
  def test_l_tells_the_device_the_numbers_and_what_came_last
    rest = ["MIDI: Knobs", "○ cc 21 1.00", "○ note 36 1.00"]
    assert_equal [rest, rest + ["● cc 77 0.50"], ["MIDI: Knobs", "○ cc 21 1.00", "● note 36 1.00"], rest], midi["meter"]
    assert_equal "MIDI: #{"x" * 80}", midi["connect"]["long"]["rows"][0], "a long name is cut"
  end

  def test_what_is_sent
    s = midi["sends"]
    assert_equal [[[0, 1]], [], [[1, 0]], []], s.values_at("pad", "off", "on", "again")
    assert_equal [2, 1], s["state"][1][2], "send_osc with a knob"
  end

  def test_a_midi_clock_is_the_beat
    c = midi["clock"]
    assert_equal [120, 0, "MIDI clock"], c["before"]
    { "start" => 10, "stop" => 15, "goOn" => 12, "place" => 33, "again" => 2 }.each do |name, beat|
      assert_in_delta 150, c[name][0], 0.01, name
      assert_in_delta beat, c[name][1], 0.001, name
    end
    assert_in_delta 150, c["other"], 0.01, "one clock at a time"
    assert_in_delta 60, c["taken"], 0.01, "another when that one is quiet"
    assert_equal [120, 4], c["quiet"].first(2), "no clock: the picture's own tempo"
    assert_in_delta 12, c["joined"][1], 0.001, "without a start: from where the picture was (2)"
    assert_in_delta 7.5, c["second"], 0.002, "a picture opened while it plays"
    assert_in_delta 20 * 60 / 120.0, c["sends"][0], 0.001, "sent by the clock's beat"
    assert_in_delta 1.25, c["sends"][1], 0.001
    assert_equal "● 60 BPM ← MIDI clock", c["row"]
  end

  # Only the clock's start and place move the picture.
  def test_a_midi_clock_that_ticks_on_after_a_rest_goes_on_from_the_picture
    [150, 150, 100].zip(midi["clock"]["rests"]) do |bpm, (was, at, speed, later)|
      assert_in_delta 7.5, was, 0.001, "2 s at 150, and 1 s without a tick"
      assert_in_delta was, at, 0.03, "not back"
      assert_in_delta bpm, speed, 0.01, "the speed of the new ticks alone"
      assert_in_delta was + bpm / 60.0, later, 0.03
    end
  end

  # cc:21, note:36 (motion), note:36 (hit), note:40 (switch), cc:22, note:50
  def test_two_windows_hear_a_pad_once_and_the_stage_goes_on_alone
    w = midi["windows"]
    assert_equal [[0, 0, 0, 0, 1, 1]] * 2, w["told"], "what was turned before the stage was open"
    %w[hit on back].each { assert_equal(*w[_1], _1) }
    assert_equal [1, 0.25, 0.25, 0, 1, 1], w["hit"][1]
    assert_equal [[0, 0.25, 0.25, 2.95, 0, 1], [0, 0, 0, 0, 0, 1]], w["hidden"], "the hand is hidden: its own ears"
    m = w["messages"]
    assert_equal [false] * 6, m["bad"]
    assert_equal [true, true, false], m.values_at("other", "older", "kept")
    assert_equal(*m["after"])
  end
end
