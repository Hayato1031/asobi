# frozen_string_literal: true

require "test_helper"
require "json"

# The browser painter works the nine motion words out as Ruby does (DESIGN.md
# section 16, "確かめ方", 式が同じ): each word with several sets of numbers,
# at times up to 10⁶ seconds and with delays, drawn by paint.js in Node
# (test/web/formula-check.mjs) as a reel of one word node, next to what 0.3's
# closed at(t) answers. Matrices and alphas within 1e-6, colours the same once
# rounded, the same frame of 3,600 for each time (at a frame's own time, that
# frame). Skipped without node.
class FormulaTest < Minitest::Test
  include AsobiTestHelper

  PAINT = File.expand_path("../lib/asobi/web/paint.js", __dir__)
  REEL_CHECK = File.expand_path("../lib/asobi/web/check.js", __dir__)
  CHECK = File.expand_path("web/formula-check.mjs", __dir__)

  # Each word's numbers: the defaults, negative numbers, the other way round,
  # from:, large numbers.
  WORDS = {
    spin: [{}, { clockwise: false }, { every: 0.37 }, { every: 1234.5, clockwise: false }],
    pulse: [{}, { to: 0.3 }, { to: 0 }, { every: 3.3, to: 50 }],
    sway: [{}, { by: -25 }, { every: 0.9, by: 720 }],
    orbit: [{ radius: 30 }, { radius: 0.5, every: 0.7 }, { radius: 1e4, every: 7.7 }],
    fade: [{}, { from: 0.9, to: 0.2 }, { from: 1, to: 0 }, { every: 11, to: 0.7 }],
    flash: [{}, { from: 0.3, to: 0.8 }, { every: 2, from: 1, to: 0 }],
    bounce: [{}, { height: -15 }, { every: 0.25, height: 1e4 }],
    drift: [{ right: 30, up: 10 }, { left: 1e4, down: 5e3, every: 9.1 }],
    shift_color: [{ from: :navy, to: :gold }, { from: :crimson, to: :teal, every: 1.7 }, { from: :transparent, to: :red },
                  { from: "rgba(10,200,30,0.4)", to: :white, every: 13 }]
  }.freeze
  EVERY = { spin: 4, pulse: 1, sway: 2, orbit: 4, fade: 2, flash: 0.5, bounce: 1, drift: 4, shift_color: 4 }.freeze
  COLORED = %i[fade flash shift_color].freeze
  FRAMES = 3600
  SEED = 2026

  def node
    found = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
    found || skip("node is not installed")
  end

  # The times, as DESIGN.md lists them, for a loop of every seconds.
  def times(every, random)
    [0.0, 1e-9, *(0..120).map { _1 / 60.0 }, every - 1e-10, every + 1e-10, every.to_f, 12.345, 1000.1, 1e6, 1e6 + 1 / 60.0, 1e6 - 1e-7,
     *random]
  end

  # The word node's numbers, as a Canvas reel writes them (every default filled in).
  def numbers(word, o)
    case word
    when :spin then o[:clockwise] == false ? { clockwise: false } : {}
    when :pulse then { to: o.fetch(:to, 1.2) }
    when :sway then { by: o.fetch(:by, 10) }
    when :orbit then { radius: o[:radius] }
    when :fade then o.key?(:from) ? { from: o[:from], to: o[:to] } : { to: o.fetch(:to, 0.2) }
    when :flash then { from: o.fetch(:from, 0), to: o.fetch(:to, 1) }
    when :bounce then { height: o.fetch(:height, 20) }
    when :drift then { dx: o.fetch(:right, 0) - o.fetch(:left, 0), dy: o.fetch(:down, 0) - o.fetch(:up, 0) }
    when :shift_color then { from: 0, to: 1 }
    end
  end

  def rgba(css) = Asobi::Color.rgba(Asobi::Color.css(css))

  # What 0.3's at(t) answers, as the painter would draw it: the matrix, the
  # alpha, the colour as written and before it is rounded.
  def answers(word, o, motion, every, t)
    art = motion.at(t)
    case word
    when :fade, :flash then { alpha: art.style.fetch(:opacity, 1.0) }
    when :shift_color
      p = Asobi::Motion.phase(t, every)
      { color: rgba(art.style[:fill]), raw: Asobi::Color.mix_rgba(o[:from], o[:to], Asobi.swell(p)) }
    else
      { matrix: art.is_a?(Asobi::Transformed) ? art.matrix.to_h.values_at(:a, :b, :c, :d, :e, :f) : [1.0, 0.0, 0.0, 1.0, 0.0, 0.0] }
    end
  end

  def cases
    random = Random.new(SEED)
    spread = Array.new(1000) { random.rand * 1e6 }
    groups = []
    loops = []
    WORDS.each do |word, sets|
      sets.each do |o|
        every = o.fetch(:every, EVERY[word])
        motion = (COLORED.include?(word) ? circle(1).colored(:navy) : circle(1)).public_send(word, **o)
        [0, 0.123, every / 7.0].each do |delay|
          at = times(every, spread)
          group = { word:, every:, delay:, params: numbers(word, o), times: at }
          group[:colors] = [rgba(o[:from]), rgba(o[:to])] if word == :shift_color
          answers = at.map { answers(word, o, motion, every, _1 - delay) }
          answers.first.each_key { |key| group[key] = answers.map { _1[key] } }
          groups << group
          loops << [every, delay]
        end
      end
    end
    loops.uniq.each do |every, delay|
      at = times(every, spread)
      # floor(p x count) a millionth of a frame early: at the time Ruby made a
      # frame for (every x i / count), that frame, not the one before by a hair of float
      groups << { word: :frames, every:, delay:, times: at, frame: at.map { ((Asobi::Motion.phase(_1 - delay, every) * FRAMES) + 1e-6).floor } }
    end
    groups
  end

  def test_the_painter_works_the_words_out_as_ruby_does
    node_path = node
    groups = cases
    out, err, status = capture3_utf8(node_path, CHECK, PAINT, REEL_CHECK, stdin_data: JSON.generate({ frames: FRAMES, groups: }))
    assert status.success?, err
    got = JSON.parse(out)
    draws = groups.sum { _1[:times].size }
    assert_equal draws, got["draws"]
    assert_empty got["failures"], "the first differences:\n#{got["failures"].join("\n")}"
    assert_operator got["matrix"], :<=, 1e-6
    assert_operator got["alpha"], :<=, 1e-6
    assert_equal groups.select { _1[:word] == :shift_color }.sum { _1[:times].size }, got["colors"]
    assert_equal groups.select { _1[:word] == :frames }.sum { _1[:times].size }, got["frames"]
    puts "\nformulas: #{got["draws"]} draws, matrices within #{got["matrix"]}, alphas within #{got["alpha"]}, " \
         "#{got["colors"]} colours (#{got["near"]} near a half), #{got["frames"]} frames" if ENV["VERBOSE"]
  end
end
