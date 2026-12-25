# frozen_string_literal: true

require "test_helper"
require "timeout"

# One number typed wrong, or a sum that came out as 1e300, used to keep a
# word making pictures until the computer's memory was full: arc(to: 1e300),
# repeat(100_000_000) ... Now each of those words knows how many it can make
# and says so before it makes any (DESIGN.md section 18).
class CountsTest < Minitest::Test
  # A word: [what it makes of a count, the most it takes, what it says].
  WORDS = {
    "repeat" => [->(n) { circle.repeat(n) }, 1_000_000,
                 "repeat needs a whole number of times from 0 to 1,000,000, like repeat(12).",
                 "repeat の times には 0 から 1,000,000 までの整数を渡してください（いまは %s）。例：repeat(12)"],
    "a picture * n" => [->(n) { circle * n }, 1_000_000,
                        "repeat needs a whole number of times from 0 to 1,000,000, like repeat(12).",
                        "repeat の times には 0 から 1,000,000 までの整数を渡してください（いまは %s）。例：repeat(12)"],
    "a motion * n" => [->(n) { circle.spin * n }, 1_000_000,
                       "repeat needs a whole number of times from 0 to 1,000,000, like repeat(12).",
                       "repeat の times には 0 から 1,000,000 までの整数を渡してください（いまは %s）。例：repeat(12)"],
    "polygon" => [->(n) { polygon(n) }, 100_000,
                  "polygon needs a whole number of sides from 3 to 100,000, like polygon(sides: 6).",
                  "polygon の sides には 3 から 100,000 までの整数を渡してください（いまは %s）。例：polygon(sides: 6)"],
    "star" => [->(n) { star(points: n) }, 100_000,
               "star needs a whole number of points from 2 to 100,000, like star(points: 5).",
               "star の points には 2 から 100,000 までの整数を渡してください（いまは %s）。例：star(points: 5)"],
    "kaleidoscope" => [->(n) { circle.move(up: 9).kaleidoscope(n) }, 10_000,
                       "kaleidoscope needs a whole number of slices from 2 to 10,000, like kaleidoscope(6).",
                       "kaleidoscope の slices には 2 から 10,000 までの整数を渡してください（いまは %s）。例：kaleidoscope(6)"],
    "trail of a picture" => [->(n) { circle.trail(n) }, 10_000,
                             "trail needs a whole number of count from 1 to 10,000, like trail(count: 5, gap: 0.1).",
                             "trail の count には 1 から 10,000 までの整数を渡してください（いまは %s）。例：trail(count: 5, gap: 0.1)"],
    "trail of a motion" => [->(n) { circle.spin.trail(n) }, 10_000,
                            "trail needs a whole number of count from 1 to 10,000, like trail(count: 5, gap: 0.1).",
                            "trail の count には 1 から 10,000 までの整数を渡してください（いまは %s）。例：trail(count: 5, gap: 0.1)"],
    "wave" => [->(n) { wave(waves: n) }, 10_000,
               "wave needs waves to be from 0 to 10,000, like wave(length: 100, height: 10, waves: 3).",
               "wave の waves には 0 から 10,000 までの数を渡してください（いまは %s）。例：wave(length: 100, height: 10, waves: 3)"]
  }.freeze

  # The block is refused, with these words, and before it has made anything
  # much. (The Timeout is only for a day when it is not refused.)
  def assert_refused(en, ja = nil, making: 2000, &block)
    before = GC.stat(:total_allocated_objects)
    error = assert_raises(ArgumentError) { Timeout.timeout(20) { instance_exec(&block) } }
    made = GC.stat(:total_allocated_objects) - before
    assert_equal en, error.message
    assert_operator made, :<, making, "#{en}: refused after making #{made} objects"
    in_language(:ja) { assert_equal ja, assert_raises(ArgumentError) { instance_exec(&block) }.message } if ja
  end

  def test_far_too_many_is_refused_at_once
    WORDS.each_value do |make, most, en, ja|
      [most + 1, 10**12, 1e300].each do |n|
        assert_refused("#{en} You gave #{n.inspect}.", format(ja, n.inspect)) { instance_exec(n, &make) }
      end
    end
  end

  # What worked before still does, up to the last one.
  def test_the_most_still_works
    assert_equal 1_000_000, circle.repeat(1_000_000).size
    assert_equal 1_000_000, (circle * 1e6).size
    assert_equal 100_001, polygon(100_000).commands.size
    assert_equal 200_001, star(100_000).commands.size
    assert_equal 20_000, circle.move(up: 9).kaleidoscope(10_000).size
    assert_equal circle, circle.trail(10_000)
    assert_kind_of Asobi::Motion, circle.spin.trail(10_000)
    assert_equal 20_001, wave(waves: 10_000).art.commands.size
    assert_equal 4001, arc(from: 0, to: 360_000).art.commands.size
    assert_equal 1_000_000, Asobi::Convert.range_items(1..1_000_000).size
  end

  # Too few, or no whole number, is told as it always was.
  def test_too_few_and_no_whole_number
    {
      -> { circle.repeat(-1) } => "repeat needs a whole number of times (0 or more), like repeat(12). You gave -1.",
      -> { circle * 2.5 } => "repeat needs a whole number of times (0 or more), like repeat(12). You gave 2.5.",
      -> { polygon(2) } => "polygon needs a whole number of sides (3 or more), like polygon(sides: 6). You gave 2.",
      -> { circle.trail(0) } => "trail needs a whole number of count (1 or more), like trail(count: 5, gap: 0.1). You gave 0.",
      -> { wave(waves: -1) } => "wave needs waves to be 0 or more, like wave(length: 100, height: 10, waves: 3). You gave -1."
    }.each { |make, en| assert_equal en, assert_raises(ArgumentError) { instance_exec(&make) }.message }
    error = assert_raises(TypeError) { circle.repeat(Asobi.by(:slider, :many)) }
    assert_includes error.message, "by(:slider, :many)"
  end

  # An arc is as long as its two ends are apart, wherever they are.
  def test_arc
    now = 1_766_595_900.25
    assert_equal arc(from: now, to: now + 90).art.commands.size, arc(from: 0, to: 90).art.commands.size
    assert_equal 4001, arc(from: 360_000, to: 0).art.commands.size
    { [74.48, 1e300] => "from: 74.48, to: 1.0e+300", [0, 360_001] => "from: 0, to: 360001",
      [-200_000, 200_000] => "from: -200000, to: 200000", [1e308, -1e308] => "from: 1.0e+308, to: -1.0e+308" }.each do |(from, to), got|
      assert_refused("arc can go round 1,000 times at most (360,000 degrees), like arc(from: 0, to: 360). You gave #{got}.",
                     "arc が回れるのは 1,000 周（360,000 度）までです（いまは #{got}）。例：arc(from: 0, to: 360)") { arc(13, from:, to:) }
    end
  end

  # Whole numbers too big for a Float are refused the same way.
  def test_numbers_beyond_a_float
    huge = 10**400
    { -> { arc(to: huge) } => "1,000 times at most", -> { arc(from: huge, to: huge) } => "1,000 times at most",
      -> { circle * huge } => "from 0 to 1,000,000", -> { polygon(huge) } => "from 3 to 100,000",
      -> { wave(waves: huge) } => "from 0 to 10,000", -> { circle.spin.trail(huge) } => "from 1 to 10,000",
      -> { (1..huge).to_art } => "1,000,000 things at most" }.each do |make, said|
      error = assert_raises(ArgumentError) { Timeout.timeout(20) { instance_exec(&make) } }
      assert_includes error.message, said
    end
  end

  # A long range is refused before it is a list.
  def test_ranges
    { 1..10**8 => "1..100000000", 0...1_000_001 => "0...1000001", 1..10**12 => "1..1000000000000", 1..1e300 => "1..1.0e+300" }.each do |range, got|
      en = "#{got} is too long to become a picture: 1,000,000 things at most. Give it a nearer end, like (1..10).to_art"
      ja = "#{got} は長すぎて絵にできません（1,000,000 個までです）。もっと短い範囲にしてください。例：(1..10).to_art"
      assert_refused(en, ja) { range.to_art }
      assert_refused(en) { range.to_art(gap: 3) }
      assert_refused(en) { [1, range].to_art }
      assert_refused(en) { circle + range }
    end
    # Letters are not counted, only looked at, up to one too many.
    assert_refused("\"a\"..\"zzzzz\" is too long to become a picture: 1,000,000 things at most. " \
                   "Give it a nearer end, like (1..10).to_art", making: 1_100_000) { ("a".."zzzzz").to_art }
    assert_includes assert_raises(ArgumentError) { (1..).to_art }.message, "never ends"
    assert_includes assert_raises(ArgumentError) { (1.5..3).to_art }.message, "never ends"
  end

  def test_everyday_ranges_are_as_they_were
    [1..5, 1...5, 5..1, 1..2.5, 1...3.0, 1..7/2r, -2..2, "a".."e", "a"..."e", "08".."11", "y".."ab", :a..:c, 2**70..2**70 + 2].each do |range|
      assert_equal range.to_a, Asobi::Convert.range_items(range), range.inspect
      assert_equal range.to_a.to_art, range.to_art, range.inspect unless range.begin.is_a?(Integer) && range.begin > 9
    end
  end

  # A swing round and round is no error: it is a picture, and its room is the
  # circle it draws, found without looking at each of its degrees.
  def test_a_swing_round_and_round
    dot = circle(4).move(right: 30)
    round = dot.sway(by: 360).room.to_a
    [361, 400.5, 1e7, -1e7, 1e300].each do |by|
      before = GC.stat(:total_allocated_objects)
      room = Timeout.timeout(20) { dot.sway(by:).room.to_a }
      assert_operator GC.stat(:total_allocated_objects) - before, :<, 20_000, "sway(by: #{by})"
      round.zip(room).each { |a, b| assert_in_delta a, b, 1e-9, "sway(by: #{by})" }
    end
    assert_operator dot.spin.sway(by: 1e9).room_reach, :<, 80 # its reach is found the same way
  end

  # As a person meets it: the picture stays, and the page says what to do.
  def test_in_a_sketch
    assert_includes Asobi::Sketch.run("show arc(13, from: 74.48, to: 1e300)\n")["error"].to_s, "1,000 times"
    assert_includes Asobi::Sketch.run("show circle.repeat(10**9).in_ring\n")["error"].to_s, "from 0 to 1,000,000"
  end

  def test_numbers_as_people_write_them
    { 0 => "0", 64 => "64", 999 => "999", 1000 => "1,000", 10_000 => "10,000", 1_234_567 => "1,234,567" }.each do |number, text|
      assert_equal text, Asobi::Check.commas(number)
    end
    assert_equal 0.5, Asobi::Check.commas(0.5)
  end
end
