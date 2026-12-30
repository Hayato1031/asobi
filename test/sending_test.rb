# frozen_string_literal: true

require_relative "test_helper"

# What a picture sends over OSC (0.5.0, DESIGN.md section 18, "OSC を送る"):
# sending after a motion and after a reaction, send_osc, the "sends" of the
# reel, and the errors. Who sends it, and when, is in live_test.rb and
# osc_out_test.rb.
class SendingTest < Minitest::Test
  Sending = Asobi::Sending

  def dot = circle(5)
  def row(count = 4) = dot.repeat(count).in_row(gap: 4)

  # What the loops of +thing+ send, to compare: [address, args, loops].
  def loops(thing) = Sending.loops(thing).map { [_1.address, _1.args, _1.loops] }

  # The "sends" of a reel as the browser reads them.
  def sends(thing, **options) = JSON.parse(JSON.generate(Asobi::Reel.of(thing, **options)["sends"]))

  # Every react's fields in the reel of +thing+, in its order.
  def reacts(reel)
    found = []
    walk = lambda do |node|
      node = node["items"] if node.is_a?(Hash) # (a part of the frames table)
      next unless node.is_a?(Array)

      found << node[1] if node[0] == "react"
      node.each(&walk)
    end
    JSON.parse(Asobi::Reel.json(reel)).slice("shared", "frames", "scene").each_value(&walk)
    found
  end

  def error(&) = assert_raises(ArgumentError, &).message

  # ---- after a motion ----

  def test_a_loop_sends_as_it_starts
    assert_equal [["/beat", [], [[0.5, [[0.0, nil]], true]]]], loops(dot.pulse(beats: 1).sending("/beat")), "in beats"
    assert_equal [["/beat", [], [[0.5, [[0.0, nil]]]]]], loops(dot.pulse(every: 0.5).sending("/beat")), "in seconds"
    assert_equal [["/a", [60, 0.5, "x"], [[2.0, [[0.0, nil]]]]]], loops(dot.spin(every: 2).sending("/a", 60, 0.5, "x"))
    assert_empty loops(dot.spin)
    assert_empty loops(dot)
  end

  def test_one_by_one_sends_each_with_its_number_written_before_or_after
    steps = [["/step", [], [[2.0, [[0.0, 0], [0.5, 1], [1.0, 2], [1.5, 3]], true]]]]
    assert_equal steps, loops(row.flash(beats: 4).one_by_one.sending("/step"))
    assert_equal steps, loops(row.flash(beats: 4).sending("/step").one_by_one)
    assert_equal [["/s", ["a"], [[2.0, [[0.0, 0], [0.25, 1], [0.5, 2], [0.75, 3]], true]]]],
                 loops(row.flash(beats: 4).one_by_one(gap: 0.25).sending("/s", "a"))
    assert_equal [["/s", [], [[1.0, [[0.0, 0], [0.4, 1], [0.8, 2], [0.2, 3]]]]]],
                 loops(row.pulse(every: 1).one_by_one(gap: 0.4).sending("/s")).then { |found| rounded(found) },
                 "a gap longer than the loop comes round"
    assert_equal [["/s", [], [[1.0, [[0.0, 0]]]]]], loops(dot.pulse.one_by_one.sending("/s")), "one picture is number 0"
  end

  # The same message from a loop in beats and from one in seconds, as long
  # now: they part when the beat comes from outside, so both are kept.
  def test_a_loop_in_beats_and_one_in_seconds_are_two
    both = [dot.pulse(beats: 1).sending("/a"), star.spin(every: 0.5).sending("/a"), dot.sway(every: Asobi.beats(1)).sending("/a")].to_art
    assert_equal [["/a", [], [[0.5, [[0.0, nil]], true], [0.5, [[0.0, nil]]]]]], loops(both)
  end

  def test_one_by_one_of_a_moving_group_and_of_your_own_motion
    assert_equal [4.0, 4], loops(row.spin(every: 1).sway(every: 4).one_by_one.sending("/s"))[0][2][0].then { [_1[0], _1[1].size] }
    assert_equal 4, loops(row.animate(2) { |d, t| d.scale(1 + t) }.one_by_one.sending("/s"))[0][2][0][1].size
    assert_equal [[0.0, 0]], loops(row.spin.animate(2) { |d, t| d.scale(1 + t) }.one_by_one.sending("/s"))[0][2][0][1],
                 "a moving group goes into your block whole"
    assert_equal [["/m", [], [[3.0, [[0.0, nil]]]]]], loops(Asobi.motion(3) { |s| dot.scale(1 + s) }.sending("/m"))
  end

  def test_the_words_after_it_keep_it
    beat = dot.pulse(beats: 1).sending("/beat")
    want = [["/beat", [], [[0.5, [[0.0, nil]], true]]]]
    {
      colored: beat.colored(:red), move: beat.move(right: 10), rotate: beat.rotate(20), scale: beat.scale(2),
      opacity: beat.opacity(0.5), "+": beat + star, under: star + beat, repeat: beat.repeat(6), in_row: beat.repeat(6).in_row,
      in_ring: beat.repeat(6).in_ring, kaleidoscope: beat.kaleidoscope(6), trail: beat.trail(count: 3),
      spin: beat.spin, animate: beat.animate(4) { |b, t| b.rotate(t * 90) }, one_by_one: beat.repeat(3).in_row.sway.one_by_one,
      beside: beat.beside(star.spin), list: [beat, star, beat].to_art, take: beat.repeat(6).in_ring.take(3),
      change_each: beat.repeat(3).in_row.change_each { |b, i| b.move(up: i) }, stack: star.sway + (beat + dot)
    }.each do |word, moving|
      assert_equal want, loops(moving), word
      assert_equal [["/beat"]], sends(moving), word
    end
    ring = row(6).in_ring.spin(every: 8).sending("/turn").trail(count: 3)
    assert_equal [["/turn", [], [[8.0, [[0.0, nil]]]]]], loops(ring.take(2)), "picked through a trail"
  end

  def test_it_takes_the_nearest_motion_word
    assert_equal 1.0, loops(dot.spin(every: 4).pulse(every: 1).sending("/a"))[0][2][0][0]
    assert_equal 4.0, loops(dot.spin(every: 4).sending("/a").pulse(every: 1))[0][2][0][0]
    both = dot.spin(every: 4).sending("/turn").pulse(every: 1).sending("/beat")
    assert_equal %w[/beat /turn], loops(both).map(&:first)
    together = (dot.pulse(every: 1) + star.spin(every: 3)).sending("/a")
    assert_equal [["/a", [], [[1.0, [[0.0, nil]]], [3.0, [[0.0, nil]]]]]], loops(together), "every loop's start"
    assert_equal loops(together), loops(star + together), "also with something behind it"
  end

  def test_the_same_message_counts_once
    twice = [dot.pulse.sending("/a", 1), star.pulse.sending("/a", 1)].to_art
    assert_equal [["/a", [1], [[1.0, [[0.0, nil]]]]]], loops(twice)
    assert_equal 2, loops([dot.pulse.sending("/a", 1), star.pulse.sending("/a", 2)].to_art).size
    assert_equal [["/a", [2], [[1.0, [[0.0, nil]]]]]], loops(dot.pulse.sending("/a", 1).sending("/a", 2)), "the last one counts"
  end

  # (a group that a number empties while you play: nothing of it starts)
  def test_an_empty_group_one_by_one_sends_nothing
    assert_equal [["/star", [], [[2.0, [[0.0, nil]]]]]], loops(row(0).pulse.one_by_one.sending("/x") + star.spin(2).sending("/star"))
    assert_equal [["/a", [], [[1.0, [[0.0, 0], [0.5, 1]]]]]], loops(row(0).spin(2).sending("/a").one_by_one + row(2).pulse.one_by_one.sending("/a"))
    refute Asobi::Reel.of(row(0).pulse.one_by_one.sending("/x")).key?("sends")
  end

  def test_a_motion_without_a_source_hides_no_other
    own = Asobi.motion(1) { star }
    beat = dot.pulse.sending("/beat")
    [own + beat, beat + own, [own, own.spin, beat].to_art, own.pulse.sending("/own") + beat].each do |thing|
      assert_includes loops(thing), ["/beat", [], [[1.0, [[0.0, nil]]]]]
    end
  end

  # The second one counts also with picture words between the two.
  def test_a_second_sending_replaces_the_first_through_picture_words
    spin = star.spin(2).sending("/a", 1)
    second = [["/a", [2], [[2.0, [[0.0, nil]]]]]]
    { colored: spin.colored(:red), trail: spin.trail(1), repeat: spin.repeat(3).in_row, "+": spin + dot, twice: spin.colored(:red) + spin,
      both: spin.move(up: 3).trail(2).rotate(9), again: spin.colored(:red).sending("/z").move(up: 3) }.each do |word, moving|
      assert_equal second, loops(moving.sending("/a", 2)), word
    end
  end

  def test_a_second_sending_leaves_what_others_send
    spin = star.spin(2).sending("/turn")
    beat = [["/beat", [], [[1.0, [[0.0, nil]]]]], ["/turn", [], [[2.0, [[0.0, nil]]]]]]
    assert_equal beat, loops(spin.colored(:red).pulse.colored(:navy).sending("/beat")), "another motion word's"
    alone = [spin.colored(:red).sending("/b"), spin]
    [alone, alone.reverse].each do |pictures| # the first is shown on its own too
      assert_equal %w[/b /turn], loops(pictures.to_art).map(&:first).sort
    end
    drums = (dot.pulse.sending("/kick") + star.pulse.sending("/snare")).sending("/any")
    assert_equal %w[/any /kick /snare], loops(drums).map(&:first)
  end

  # OSC has two kinds of numbers, and Ruby's == does not tell them apart.
  def test_a_whole_number_and_a_float_are_two_messages
    keys = [1, 1.0].map.with_index { |number, i| star.pulse.when_pressed("ab"[i]).sending("/n", number) }
    reel = Asobi::Reel.of(keys.to_art)
    assert_equal [0, 1], reacts(reel).map { _1["send"] }
    assert_equal [Integer, Float], reel["sends"].map { _1.args.first.class }
    values = Array.new(2) { star.pulse.when_clicked.sending("/v", by(:slider, :size) * 2 + 1, by(:osc, "/in", in: 0..127), on_midi(note: 1)) }
    assert_equal 1, Asobi::Reel.of(values.to_art)["sends"].size, "the same values, written twice"
  end

  def test_sending_leaves_the_picture_and_the_random_order_alone
    draw = lambda do |sends|
      Asobi::Random.session_seed = 7
      moving = row.scattered.pulse
      moving = moving.sending("/a") if sends
      Asobi::Reel.of([moving, row.scattered].to_art).except("sends")
    end
    assert_equal draw.(false), draw.(true)
  ensure
    Asobi::Random.session_seed = ::Random.new_seed
  end

  # ---- after a reaction ----

  def test_every_reaction_word_sends
    pulse = dot.pulse
    [pulse.when_clicked, pulse.when_clicked(toggle: true), pulse.while_hovered, pulse.when_hovered, pulse.when_pressed("a"),
     pulse.on_beat, pulse.on_osc("/kick")].each do |reaction|
      sent = reaction.sending("/note", 60)
      assert_equal Sending.new(on: :reaction, address: "/note", args: [60]), sent.sent, reaction.inspect
      reel = Asobi::Reel.of(sent)
      assert_equal [["/note"]], JSON.parse(JSON.generate(reel["sends"]))
      assert_equal [0], reacts(reel).map { _1["send"] }
      assert_equal reacts(Asobi::Reel.of(reaction)), reacts(reel).map { _1.except("send") }, "the rest as it was"
    end
    assert_nil pulse.when_clicked.sent
    assert_empty loops(pulse.when_clicked.sending("/note")), "it is no loop's"
  end

  def test_a_reaction_sends_values_as_they_are_then
    sent = dot.pulse.when_clicked.sending("/note", by(:mouse_x), 3, "x", by(:slider, :size))
    assert_equal [["/note", { "turn" => "value", "from" => "mouse_x" }, { "turn" => "value", "slider" => "size" }]], sends(sent)
    reel = Asobi::Reel.of(sent)
    assert_equal({ "sliders" => ["size"] }, reel["values"], "what they follow is declared")
    assert_equal [0.25, 3, "x", 0.75], reel["sends"].first.filled([0.25, 0.75])
    assert_equal [1.0, 3, "x", 0.0], reel["sends"].first.filled([1, 0]), "a value is always a Float"
  end

  def test_sending_and_sounding_go_together
    pulse = dot.pulse
    one = pulse.when_clicked.sending("/a").sounding(:pop)
    assert_equal one, pulse.when_clicked.sounding(:pop).sending("/a")
    assert_equal({ "turn" => "click", "sound" => "pop", "send" => 0 }, reacts(Asobi::Reel.of(one)).first)
    clock = dot.spin.pulse.when_clicked.sending("/a").sounding(:pop)
    assert_equal({ "turn" => "click", "sound" => "pop", "send" => 0 }, reacts(Asobi::Reel.of(clock)).first)
    assert_equal [["/a"]], sends(clock)
    assert_equal reacts(Asobi::Reel.of(clock)), reacts(Asobi::Reel.of(dot.spin.pulse.when_clicked.sounding(:pop).sending("/a")))
  end

  def test_a_reaction_and_the_loops_around_it_send_their_own
    both = dot.spin(every: 4).sending("/turn").pulse.when_clicked.sending("/hit")
    assert_equal [["/hit"], ["/turn"]], sends(both), "the reactions first"
    assert_equal [["/turn", [], [[4.0, [[0.0, nil]]]]]], loops(both)
    assert_equal [["/hit"], ["/turn"]], sends(both.repeat(4).in_row.take(2))
  end

  def test_the_copies_of_a_reaction_share_one_message
    reel = Asobi::Reel.of(dot.pulse.when_clicked.sending("/a").repeat(5).in_row + star.pulse.when_pressed("b").sending("/b") +
                          dot.spin.when_clicked.sending("/a"))
    assert_equal [["/a"], ["/b"]], JSON.parse(JSON.generate(reel["sends"]))
    assert_equal [0, 0, 0, 0, 0, 1, 0], reacts(reel).map { _1["send"] }
  end

  def test_a_reaction_in_your_own_block_sends
    sent = row.animate(2) { |d, t| d.rotate(t * 90).pulse.when_clicked.sending("/a", 1) + star }
    reel = Asobi::Reel.of(sent)
    assert_equal [["/a"]], JSON.parse(JSON.generate(reel["sends"]))
    assert_equal [0], reacts(reel).map { _1["send"] }.uniq
  end

  # ---- send_osc ----

  def sketch(code, **) = Asobi::Sketch.run(code, name: "a.rb", **)

  def test_send_osc_is_a_line_like_play
    reel = sketch(<<~RUBY)
      send_osc "/cutoff", by(:slider, :cutoff)
      show circle(10)
      send_osc "/xy", by(:mouse_x), "and", by(:mouse_y)
    RUBY
    assert_nil reel["error"]
    assert_equal [["/cutoff", { "turn" => "value", "slider" => "cutoff" }],
                  ["/xy", { "turn" => "value", "from" => "mouse_x" }, { "turn" => "value", "from" => "mouse_y" }]],
                 JSON.parse(JSON.generate(reel["sends"]))
    assert_equal({ "sliders" => ["cutoff"] }, reel["values"])
    assert_equal %i[change change], reel["sends"].map(&:on)
    assert_equal [0.5, "and", 1.0], reel["sends"].last.filled([0.5, 1])
    assert_nil sketch("show circle(10)\n")["sends"], "the next run starts without them"
  end

  def test_every_source_a_value_has_can_go
    codes = ["by(:osc, \"/in\", in: 0..127)", "on_osc(\"/in\")", "when_pressed(\"1\", toggle: true)", "when_pressed(\"z\")", "on_beat",
             "by(:mic, :low)", "by(:music, bands: 8).first"]
    reel = sketch("#{codes.each_with_index.map { |code, i| "send_osc \"/v#{i}\", #{code}\n" }.join}show circle(10)\n")
    assert_nil reel["error"]
    heads = codes.map { |code| JSON.parse(JSON.generate(Asobi::Canvas.react_fields(turn: "value", **eval(code).reaction))) } # rubocop:disable Security/Eval
    assert_equal(heads.each_with_index.map { |head, i| ["/v#{i}", head] }, JSON.parse(JSON.generate(reel["sends"])))
    assert_equal({ "toggles" => ["1"], "bands" => 8, "osc" => ["/in"] }, reel["values"])
  end

  def test_a_later_line_for_the_same_address_replaces_it
    sketch("send_osc \"/a\", by(:mouse_x)\nsend_osc \"/b\", by(:mouse_x)\nsend_osc \"/a\", by(:mouse_y)\nshow circle(10)\n")
    assert_equal [["/b", "mouse_x"], ["/a", "mouse_y"]], Asobi::Sketch.sends.map { [_1.address, _1.values.first.source] }
  end

  def test_the_order_of_the_sends
    reel = sketch(<<~RUBY)
      send_osc "/change", by(:mouse_x)
      show circle(5).spin.sending("/loop") + circle(5).pulse.when_clicked.sending("/hit")
    RUBY
    assert_equal %w[/hit /loop /change], reel["sends"].map(&:address)
    assert_equal %i[reaction loop change], reel["sends"].map(&:on)
  end

  def test_a_preview_waits_and_the_whole_reel_has_the_same_sends
    code = <<~RUBY
      send_osc "/cutoff", by(:slider, :cutoff)
      show circle(5).animate(1) { |d, t| d.scale(1 + t) }.sending("/a")
    RUBY
    first = sketch(code, preview: true)
    assert first["pending"]
    whole = Asobi::Sketch.finish
    refute whole.key?("pending")
    assert_equal [["/a"], ["/cutoff", { "turn" => "value", "slider" => "cutoff" }]], JSON.parse(JSON.generate(whole["sends"]))
    assert_equal whole["sends"], first["sends"]
    sketch(code, preview: true)
    slowly = Asobi::Sketch.finish_some(0.0001) while Asobi::Sketch.waiting?
    assert_equal whole["sends"], slowly["sends"]
  end

  # ---- where nothing is sent ----

  def test_the_svg_renderer_draws_the_same_and_sends_nothing
    moving = row.flash(beats: 4).one_by_one
    [:of, :preview].each do |made|
      plain = Asobi::Reel.public_send(made, moving, renderer: :svg)
      assert_equal plain, Asobi::Reel.public_send(made, moving.sending("/step"), renderer: :svg)
    end
    assert_equal Asobi::Reel.of(dot.pulse.when_clicked, renderer: :svg),
                 Asobi::Reel.of(dot.pulse.when_clicked.sending("/a"), renderer: :svg)
    assert_equal dot.pulse.when_clicked.to_svg, dot.pulse.when_clicked.sending("/a").to_svg
    assert_equal dot.pulse.at(0.3), dot.pulse.sending("/a").at(0.3)
  end

  def test_a_reel_that_sends_nothing_is_as_it_was
    refute Asobi::Reel.of(dot).key?("sends")
    refute Asobi::Reel.of(dot.spin).key?("sends")
    refute Asobi::Reel.of(dot.pulse.when_clicked).key?("sends")
  end

  # ---- the errors, in both languages ----

  def taught(key, **vars, &action)
    assert_equal Asobi::Messages.text(key, **vars), error(&action)
    in_language(:ja) { assert_equal Asobi::Messages.text(key, **vars), error(&action) }
  end

  def test_nothing_starts_there
    [
      -> { dot.sending("/a") }, -> { row.sending("/a") }, -> { [8, [1, 2]].to_art.sending("/a") },
      -> { dot.pulse.by(:mouse_x).sending("/a") }, -> { dot.spin.pulse.by(:mouse_x).sending("/a") },
      -> { dot.pulse.sending("/a").by(:mouse_x) }, -> { dot.spin.pulse.sending("/a").by(:mouse_x) },
      -> { by(:mouse_x).sending("/a") }, -> { dot.pulse.when_clicked.colored(:red).sending("/a") },
      -> { dot.animate(2) { |d, _| d.spin.sending("/a") }.at(0) }, -> { Asobi.motion(2) { dot.spin.sending("/a") }.at(1) },
      -> { row.spin.change_each { |d, i| d.pulse.sending("/a", i) } }
    ].each { |action| taught(:sending_needs_moment, &action) }
  end

  def test_a_sending_motion_taken_into_a_block_is_taught
    beat = dot.pulse.sending("/beat")
    taught(:sending_needs_moment) { dot.animate(2) { |d, _| d + beat }.at(0) }
    taught(:sending_needs_moment) { Asobi::Reel.of(dot.animate(2) { |d, _| d + beat }) }
    taught(:sending_needs_moment) { row.spin.change_each { |d, _| d + beat } }
    assert_equal [["/beat"]], sends(row.change_each { |d, _| d + beat }), "a still row's block is no motion's"
  end

  def test_the_reaction_word_comes_first
    {
      when_clicked: [-> { _1.when_clicked }, "dot.pulse.when_clicked"], while_hovered: [-> { _1.while_hovered }, "dot.pulse.while_hovered"],
      when_hovered: [-> { _1.when_hovered }, "dot.pulse.when_hovered"],
      when_pressed: [-> { _1.when_pressed("1") }, "dot.pulse.when_pressed(\"a\")"], on_beat: [-> { _1.on_beat }, "dot.pulse.on_beat"],
      on_osc: [-> { _1.on_osc("/k") }, "dot.pulse.on_osc(\"/kick\")"]
    }.each do |word, (react, example)|
      example += ".sending(\"/a\", 60)"
      taught(:sending_before_reaction, word:, example:) { react.(dot.pulse.sending("/a", 60)) }
      taught(:sending_before_reaction, word:, example:) { react.(dot.spin.pulse.sending("/a", 60)) }
      taught(:sending_before_reaction, word:, example:) { react.(star.pulse + dot.pulse.sending("/a", 60)) }
      taught(:sending_before_reaction, word:, example:) { react.(dot.pulse.sending("/a", 60).trail(count: 2)) }
      taught(:sending_before_reaction, word:, example:) { react.(row.pulse.sending("/a", 60).one_by_one) }
      react.(dot.spin.sending("/a", 60).pulse) # the spin goes on with the clock, and sends
    end
  end

  def test_a_loop_sends_no_value
    low = by(:music, :low)
    taught(:value_in_loop, value: "by(:music, :low)", example: "send_osc \"/level\", by(:music, :low)") do
      row.flash.sending("/level", 1, low, by(:mouse_x))
    end
  end

  def test_send_osc_needs_a_value
    taught(:send_osc_needs_value, got: "send_osc \"/a\", 5") { Asobi.send_osc("/a", 5) }
    taught(:send_osc_needs_value, got: "send_osc \"/a\"") { Asobi.send_osc("/a") }
    reel = sketch("show circle(5)\nsend_osc \"/a\", 5, \"x\"\n")
    assert_includes reel["error"], "a.rb:2  send_osc sends a value whenever it changes"
    assert_includes reel["error"], "You gave send_osc \"/a\", 5, \"x\"."
  end

  def test_what_can_go_with_it
    { 0 => 0, -2**31 => -2**31, 2**31 - 1 => 2**31 - 1, 0.25 => 0.25, 1e38 => 1e38, 1/4r => 0.25, "ピアノ" => "ピアノ", "" => "" }
      .each { |given, sent| assert_equal [sent], dot.pulse.sending("/a", given).sent.args }
    assert_instance_of Float, dot.pulse.sending("/a", 3/1r).sent.args.first
    assert_equal ["é"], dot.pulse.sending("/a", "\xE9".dup.force_encoding("ISO-8859-1")).sent.args
    assert_equal 8, dot.pulse.sending("/a", *1..8).sent.args.size
    mine = +"mine"
    sent = dot.pulse.sending("/a", mine).sent
    mine << "!"
    assert_equal ["mine"], sent.args, "a copy: the sketch may change its own text"
    assert_equal 1000, dot.pulse.sending("/a", "x" * 1000).sent.args.first.size
  end

  def test_what_cannot_go_with_it
    { :b => ":b", nil => "nil", true => "true", [1, 2] => "[1, 2]", 2**31 => "2147483648", -2**31 - 1 => "-2147483649",
      Float::NAN => "NaN", Float::INFINITY => "Infinity", 1e39 => "1.0e+39", Complex(1, 2) => "(1+2i)", "a\0b" => "a\0b".inspect,
      "\xFF" => "\"\\xFF\"" }.each do |given, got|
      taught(:bad_osc_args, word: :sending, example: "sending(\"/note\", 60, \"piano\")", got:) { dot.pulse.sending("/a", 1, given) }
      taught(:bad_osc_args, word: :sending, example: "sending(\"/note\", 60, \"piano\")", got:) { dot.pulse.when_clicked.sending("/a", given) }
    end
    taught(:bad_osc_args, word: :sending, example: "sending(\"/note\", 60, \"piano\")", got: "1, 2, 3, 4, 5, 6, 7, 8, 9") do
      dot.pulse.sending("/a", *1..9)
    end
    taught(:bad_osc_args, word: :send_osc, example: "send_osc \"/xy\", by(:mouse_x), by(:mouse_y)", got: ":low") do
      Asobi.send_osc("/a", :low, by(:mouse_x))
    end
    assert_includes error { dot.pulse.sending("/a", "x" * 1001) }, "You gave \"#{"x" * 76}....", "a long text is cut in the error"
  end

  def test_addresses_follow_the_rule_of_listening
    taught(:bad_osc_address, example: "sending(\"/step\")", got: ":step") { dot.pulse.sending(:step) }
    taught(:bad_osc_address, example: "sending(\"/step\")", got: "nil") { dot.pulse.sending }
    taught(:bad_osc_address, example: "sending(\"/note\")", got: "\"note\"") { dot.pulse.when_clicked.sending("note", 60) }
    taught(:bad_osc_address, example: "send_osc \"/cut\", by(:slider, :cutoff)", got: ":cut") { Asobi.send_osc(:cut, by(:mouse_x)) }
    taught(:bad_osc_address, example: "send_osc \"/cutoff\", by(:slider, :cutoff)", got: "\"/a b\"") { Asobi.send_osc("/a b", by(:mouse_x)) }
  end

  def test_sixteen_different_messages_and_a_thousand_a_second
    many = ->(n) { Array.new(n) { |i| dot.pulse.sending("/a#{i}") }.to_art }
    assert_equal 16, Asobi::Reel.of(many.(16))["sends"].size
    taught(:too_many_sends, count: 17, rate: 17) { Asobi::Reel.of(many.(17)) }
    taught(:too_many_sends, count: 17, rate: 0) do
      Asobi::Reel.of(Array.new(17) { |i| dot.pulse.when_clicked.sending("/a", i) }.to_art)
    end
    lights = ->(n) { dot.repeat(n).in_grid(columns: 40).flash(every: 1).one_by_one.sending("/light") }
    assert_equal 1000, Asobi::Reel.of(lights.(1000))["sends"].first.loops[0][1].size
    taught(:too_many_sends, count: 1, rate: 1001) { Asobi::Reel.of(lights.(1001)) }
  end

  private

  def rounded(found) = found.map { |a, args, loops| [a, args, loops.map { |e, at| [e, at.map { |t, n| [t.round(9), n] }] }] }
end
