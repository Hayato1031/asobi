# frozen_string_literal: true

require_relative "test_helper"
require "asobi/live"
require "json"
require "socket"
require "stringio"
require "tmpdir"

# when_hovered (0.5.0, DESIGN.md section 18): the pointer coming over a
# picture plays its motion once, to its end. Here: the word, its reel (that of
# when_clicked but for the head of the react), its errors, and what the
# browser does with it, on a pretend page (test/web/pending-check.js) and in
# headless Chrome with the live view and its other window
# (test/web/hovered-check.mjs). The lists of all the reaction words are in
# reaction_test.rb, values_test.rb and sending_test.rb.
class HoveredTest < Minitest::Test
  PLAYER = File.expand_path("../lib/asobi/web/player.js", __dir__)

  def dot = Asobi.circle(5)
  def pulse = @pulse ||= dot.pulse(every: 2)

  # The heads of the reacts in a picture's reel.
  def heads(picture) = Asobi::Reel.json(Asobi::Reel.of(picture)).scan(/\["react",(\{[^}]*\})/).flatten

  # ---- the word ----

  def test_it_is_a_hover_that_plays_once
    part = pulse.when_hovered
    assert_kind_of Asobi::Reaction, part
    assert_equal ["hover", true], [part.turn, part.once]
    assert_match(/\A#<Asobi::Reaction hover once #<Asobi::Motion /, part.inspect)
    assert_equal part, pulse.when_hovered
    refute_equal part, pulse.while_hovered, "two words, two pictures"
    assert_nil pulse.while_hovered.once
    assert_nil pulse.when_clicked.once
    assert_equal [part.moments, part.rest], [pulse.when_clicked.moments, pulse.when_clicked.rest]
    assert_equal ['{"turn":"hover","once":true}'], heads(part)
    assert_equal ['{"turn":"hover","once":true}'], heads([dot.spin, dot].to_art.when_hovered), "a group too"
    assert_equal ['{"turn":"hover"}'], heads(pulse.while_hovered), "while_hovered is written as before"
  end

  # Whatever is written with it, the reel is when_clicked's with another head.
  def test_its_reel_is_when_clicked_s_but_for_the_head
    star = Asobi.star(radius: 8)
    {
      "alone" => -> { pulse.public_send(_1) },
      "the nearest word only" => -> { star.spin.pulse.public_send(_1) },
      "a word after it" => -> { pulse.public_send(_1).spin },
      "two words after it" => -> { pulse.public_send(_1).spin(every: 3).orbit(radius: 9) },
      "repeated" => -> { pulse.public_send(_1).repeat(5).in_row },
      "a whole row" => -> { pulse.repeat(5).in_row.public_send(_1) },
      "one by one" => -> { dot.repeat(5).in_row.pulse.one_by_one.public_send(_1) },
      "each in its own loop" => -> { (star.spin(every: 2) + pulse).public_send(_1) },
      "a trail" => -> { star.orbit(radius: 9).trail(3).public_send(_1) },
      "your own motion" => -> { star.animate(0.2) { |s, t| s.colored(t < 0.5 ? :gold : :navy) }.public_send(_1) },
      "beside a value" => -> { pulse.public_send(_1) + star.spin.by(:mouse_x) },
      "turned by a value" => -> { pulse.public_send(_1).spin.by(:slider, :turn) },
      "with a sound" => -> { pulse.public_send(_1).sounding(:pop) },
      "with a note" => -> { star.spin.pulse.public_send(_1).sounding(:c4) },
      "sending" => -> { pulse.public_send(_1).sending("/note", 60, by(:mouse_x)) },
      "both" => -> { pulse.public_send(_1).sending("/note").sounding(:kick) },
      "both, the other way round" => -> { pulse.public_send(_1).sounding(:kick).sending("/note") },
      "taken apart" => -> { dot.repeat(5).in_row.pulse.public_send(_1).take(2) },
      "in new colours" => -> { pulse.public_send(_1).colored(:gold, all: true) }
    }.each do |name, make|
      was, is = %i[when_clicked when_hovered].map { |word| Asobi::Reel.json(Asobi::Reel.of(make.(word))) }
      assert_includes was, '["react",{"turn":"click"', name
      assert_equal was.gsub('["react",{"turn":"click"', '["react",{"turn":"hover","once":true'), is, name
    end
  ensure
    Asobi::Sketch.forget
  end

  # Ruby's own reading of the clock: one loop, then at rest; while_hovered goes on.
  def test_it_rests_after_one_loop
    at = ->(picture, drive) { Asobi::Clock.at(Asobi::Clock.of(picture), 9.0, drive).to_svg }
    assert_equal at.(pulse.when_clicked, 0.5), at.(pulse.when_hovered, 0.5)
    refute_equal at.(pulse.when_hovered, 0.0), at.(pulse.when_hovered, 0.5)
    assert_equal at.(pulse.when_hovered, 0.0), at.(pulse.when_hovered, 2.5)
    assert_equal at.(pulse.while_hovered, 0.5), at.(pulse.while_hovered, 2.5)
  end

  # ---- its errors: each says what differs, and shows a line that runs ----

  def test_what_is_wrong_is_taught
    planet = Class.new do
      include Asobi::Art

      def to_art = when_hovered
    end
    none = ["when_hovered has no toggle:", "flower.spin.when_clicked(toggle: true)"]
    {
      "a still picture" => [-> { dot.when_hovered }, "when_hovered", "flower.pulse.when_hovered"],
      "a switch" => [-> { pulse.when_hovered(toggle: true) }, *none],
      "a switch, off" => [-> { pulse.when_hovered(toggle: false) }, *none],
      "after another reaction" => [-> { pulse.when_clicked.when_hovered }, "when_hovered", "flower.pulse.when_hovered"],
      "bare, inside a class" => [-> { planet.new.to_art }, "Inside a class", "circle(20).pulse.when_hovered"],
      "sending before it" => [-> { pulse.sending("/a", 60).when_hovered }, "when_hovered", 'dot.pulse.when_hovered.sending("/a", 60)'],
      "a sound with no reaction" => [-> { pulse.sounding(:pop) }, "when_hovered", "dot.pulse.when_clicked.sounding(:pop)"]
    }.each do |name, (write, says, example)|
      e = assert_raises(ArgumentError, name) { write.call }
      assert_includes e.message, says, name
      assert_includes e.message, example, name
      assert_nil Asobi::Sketch.run("flower = dot = star(5, 20)\nshow #{example}\n")["error"], example
    end
    assert_raises(ArgumentError, "it takes nothing else") { pulse.when_hovered(:mouse_x) }
    in_language(:ja) do
      { -> { pulse.when_hovered(toggle: true) } => "when_hovered には toggle: はありません。",
        -> { dot.when_hovered } => "例：flower.pulse.when_hovered" }.each do |write, says|
        assert_includes assert_raises(ArgumentError) { write.call }.message, says
      end
    end
  end

  # The reel of 0.3 has no hover that plays once; a still file shows it at rest.
  def test_renderer_svg_teaches_about_it_and_a_saved_svg_draws_it_at_rest
    star = Asobi.star(radius: 10)
    message = "when_hovered plays only on the Canvas renderer. Leave out renderer: :svg, like show flower"
    all = [pulse.when_hovered, pulse.when_hovered.sounding(:pop), star.spin.pulse.when_hovered, [star, pulse.when_hovered].to_art,
           [star, pulse.when_hovered].to_art.spin, [star.spin.pulse.when_clicked, star.spin.pulse.when_hovered].to_art]
    all.each do |picture|
      assert_equal message, assert_raises(ArgumentError) { Asobi::Reel.of(picture, renderer: :svg) }.message, picture.inspect
      assert_equal "canvas", Asobi::Reel.of(picture)["asobi"]
    end
    assert_raises(ArgumentError) { Asobi::Reel.preview(all[2], renderer: :svg) }
    assert_includes Asobi::Sketch.run("show circle.pulse.when_hovered, renderer: :svg\n")["error"], message
    in_language(:ja) do
      assert_equal "when_hovered は Canvas でだけ動きます。renderer: :svg を外してください。例：show flower",
                   assert_raises(ArgumentError) { Asobi::Reel.of(all[0], renderer: :svg) }.message
    end
    assert_equal pulse.when_clicked.to_svg, pulse.when_hovered.to_svg
    Dir.mktmpdir do |dir|
      pulse.when_hovered.save(path = File.join(dir, "x.html"))
      assert_includes File.read(path, encoding: "UTF-8"), '["react",{"turn":"hover","once":true},'
      assert_raises(ArgumentError) { pulse.when_hovered.save(path, renderer: :svg) }
    end
  end

  # ---- the player ----

  # On a pretend page, frame by frame, with asobi's own check and painter.
  # Reacts 0 to 4 are upright bars side by side, 5 is one of while_hovered.
  def test_the_player_plays_it_once_each_time_the_pointer_comes
    out, err, status = capture3_utf8(node, File.expand_path("web/pending-check.js", __dir__), PLAYER)
    assert status.success?, err
    copies, r = JSON.parse(out).values_at("copies", "once")
    frame = 1.0 / 60
    starts = ->(*which) { (0..5).map { which.include?(_1) ? frame.round(3) : 0 } }

    run = r["strum"]
    assert_equal starts.(0, 1, 2, 3, 4), run["first"], "400 pixels in one frame: all five, in the next one"
    assert_equal [0.517] * 5 + [0], run["half"], "they go on without the pointer"
    assert_equal [0] * 6, run["over"], "and rest after their one loop"
    assert_equal 0, run["drawsAtRest"]
    assert_equal run["told"].sort, run["told"]
    [220, 310, 400, 490, 580].zip(run["told"]) do |x, at|
      assert_in_delta (x - 100) / 600.0, at, 20 / 600.0, "each sends its own place"
    end
    assert_equal [starts.(0, 1, 2, 3, 4), 10], run["back"], "and again on the way back"
    assert_equal({ "thin" => 12, "places" => 32 }, r["looks"], "thin lines too, all of twelve; at most 32 places in a frame")

    comes = r["comes"]
    assert_equal starts.(4), comes["entered"], "it left and came in elsewhere: nothing of the way between"
    assert_equal [[0] * 6, 1], comes["stayed"], "once, however long it stays"
    assert_equal [0, 0, 0, 0, 0.333, 0], comes["back"]
    assert_in_delta 0.033, comes["again"][4], 0.001, "it comes again while it plays: from the start"
    assert_operator comes["on"][4], :>, comes["again"][4], "away for a moment only: it goes on"
    assert_equal 3, comes["told"]

    rests = r["rests"]
    assert_equal [0, 0.5], rests["swells"]
    assert_in_delta 2 * frame, rests["beside"][0], 0.001, "one that swells over its neighbour leaves it to the pointer"
    assert_operator rests["on"], :>, rests["beside"][1], "and does not begin again where it is not at rest"
    assert_equal 2, rests["told"]
    assert_equal 1, r["bundle"], "a bundle of thin lines, crossed slowly, is one string"

    assert_equal ["0,0,0,0,0,0", 0], r["pause"]["paused"], "P: nothing starts"
    assert_equal [2], playing(r["pause"]["after"]), "then only what is under it"

    rest, told = r["fingers"]["rest"]
    assert_equal [[0, 4], 2], [playing(rest), told], "two fingers: none between them, each once"
    assert_in_delta 0.033, r["fingers"]["lands"][0], 0.001, "a finger that lands on one that plays: from the start"
    assert_equal [0, 1, 2, 3, 4], playing(r["lifted"]["lifted"]), "lifted in the same frame: all it ran over"
    assert_operator r["lifted"]["down"], :>, 0
    assert_equal 0, r["lifted"]["up"], "a finger lifted hovers nothing"

    assert_equal [0.033, 1], [r["ring"]["ring"][0][0], r["ring"]["ring"][1]], "a ring crossed twice in a frame: one start"
    assert_equal [true, 0], r["ring"].values_at("round", "left"), "while_hovered beside it as ever"
    assert_equal [[1, 0]] * 7, r["ball"], "a ball that jumps from a still pointer and lands on it jumps once"
    assert_equal 4, r["goesBy"], "one that goes by under it four times plays four times"

    renewed = r["renewed"]
    assert_equal [1, 2], playing(renewed["before"])
    assert_equal renewed["before"].map { _1.zero? ? 0 : (_1 + 0.1).round(3) }, renewed["same"], "a new reel: the same go on"
    assert_equal 2, renewed["told"], "and the pointer that stands starts nothing"
    assert_equal [2], playing(renewed["changed"]), "while_hovered in its place rests"

    assert_equal [0, 0], r["stage"].values_at("differ", "refused"), "another window draws the same"
    assert_operator r["stage"]["most"], :>, 0.9
    assert_equal [[0, 1, 2, 3, 4], [5]], r["stage"].values_at("plays", "hovers"), "what is told to it"
    assert_equal [true, false, false], r["stage"]["takes"], "it takes no such react as hovered, no other as played"

    assert_equal ["a0 b0 a0 b0 c0 c0", "a0 b0 a1 b1 c0 c0", "a0 b0 a2 b0 c0 c0", "a0 b0 a1 b0 c0 c0", "a0 b0 a0 b0 c0 c0",
                  "a0 b0 a0 b0 c1 c0", "a0 b0 a0 b0 c0 c0"], copies, "the copies of an SVG reel, by the same code, as before"
  end

  def playing(drives) = drives.each_index.reject { drives[_1].zero? }

  def node
    found = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
    found || skip("node is not installed")
  end

  BARS = <<~RUBY
    bar = rect(10, 90).colored(:gold).pulse(every: 1, to: 1.2).when_hovered.sounding(:pop).sending("/pluck", by(:mouse_x))
    dot = circle(4).colored(:navy).orbit(radius: 6, every: 3).move(down: 100)
    show bar.repeat(5).in_row(gap: 35) + dot, paper: [400, 300]
  RUBY

  # The real thing: the live view, its other window, a mouse and a finger in
  # headless Chrome, and the OSC that arrives. Skipped without node or Chrome.
  def test_in_the_live_view_and_its_other_window
    ear = UDPSocket.new.tap { _1.bind("127.0.0.1", 0) } # in Sonic Pi's place
    server = Asobi::Live::Server.new(port: 0, osc_port: 0, osc_to: ["127.0.0.1", ear.addr[1]], out: StringIO.new)
    reel = Asobi::Sketch.run(BARS, name: "bars.rb")
    assert_nil reel["error"]
    server.push(reel)
    out, err, status = capture3_utf8(node, File.expand_path("web/hovered-check.mjs", __dir__), server.url)
    skip "Chrome or this node cannot run the page: #{err.lines.first}" if status.exitstatus == 2
    assert status.success?, err
    puts "", err if err.include?("tried again:")
    r = JSON.parse(out)
    puts "", JSON.pretty_generate(r) if ENV["VERBOSE"]
    assert_empty r["errors"]
    { "strum" => [0, 1, 2, 3, 4], "again" => [2, 2], "touch" => [0, 1, 2, 3, 4] }.each do |name, reacts|
      flat, stage, sounds = r[name].values_at("flat", "stage", "sounds")
      assert_equal reacts, flat.map(&:first), name
      assert_equal flat.map { _1.first(2) }, stage.map { _1.first(2) }, "#{name}: the same from the same moment in the other window"
      assert_equal reacts.tally.transform_keys(&:to_s), sounds, "#{name}: each start sounds once"
    end
    %w[strum touch].each do |name|
      assert_equal 1, r[name]["flat"].map { _2 }.uniq.size, "#{name}: passed in one frame, they begin together"
      r[name]["flat"].each { |_, _, longest| assert_operator longest, :>, 0.5, "#{name}: they go on without the pointer" }
    end
    first, again = r["again"]["flat"]
    assert_operator first[2], :>, 0.4, "it goes on without the pointer"
    assert_operator again[1], :>, first[1] + 0.4, "it comes again: from the start"
    assert_operator again[2], :>, 0.5, "and to its end"

    # Each start sends the place where the pointer came over it. (Those of one frame arrive in any order: each is a request.)
    places = Array.new(12) { ear.wait_readable(10) ? ear.recv(512).unpack1("@12g") : flunk("#{_1} of 12 messages") }
    middles = r["bars"].map { |left, right| (left + right) / 2.0 / 800 }
    [*places[0, 5].sort, *places[5, 2], *places[7, 5].sort].zip(middles + [middles[2]] * 2 + middles) do |got, want|
      assert_in_delta want, got, 0.03, "each sends its own place: #{places}"
    end
    refute ear.wait_readable(0.2), "and nothing more"
  ensure
    server&.stop
    ear&.close
  end
end
