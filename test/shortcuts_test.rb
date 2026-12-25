# frozen_string_literal: true

require_relative "test_helper"
require "json"
require "tmpdir"

# The painter's shortcuts (DESIGN.md section 18, "描き方") change no picture:
# test/web/shortcuts-check.mjs draws pictures made to catch them with
# lib/asobi/web/paint.js, with the same painter without them, and with one
# that takes them blindly, in headless Chrome without a GPU, as a window of
# 600 x 450 shows them at scale 1 and 2. Skipped without node or Chrome.
# test/paint_test.rb says which picture goes which way. VERBOSE=1 prints the
# numbers; SHORTCUTS=--gpu draws with a GPU.
class ShortcutsTest < Minitest::Test
  PAINT = File.expand_path("../lib/asobi/web/paint.js", __dir__)
  CHECK = File.expand_path("../lib/asobi/web/check.js", __dir__)
  TOOL = File.expand_path("web/shortcuts-check.mjs", __dir__)
  CHROMES = ["/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"].freeze
  NAMES = %w[google-chrome google-chrome-stable chromium chromium-browser].freeze
  SIZES = [[600, 450], [1200, 900]].freeze

  def which(name)
    ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, name) }.find { File.executable?(_1) }
  end

  def chrome?
    return File.executable?(ENV["CHROME"]) if ENV["CHROME"]
    CHROMES.any? { File.executable?(_1) } || NAMES.any? { which(_1) }
  end

  # { name => [picture (or pictures), frames] } drawn: { name => { "taken" =>
  # [[share of pixels more than 8 of 255 apart, worst], ...], "blind" => ... } }.
  def compare(cases)
    node = which("node")
    skip "node is not installed" unless node
    skip "Chrome is not installed (set CHROME=/path/to/chrome)" unless chrome?
    input = cases.transform_values do |pictures, frames|
      { reels: (pictures.is_a?(Array) ? pictures : [pictures]).map { Asobi::Reel.of(_1, renderer: :canvas, paper: [400, 300]) }, frames: }
    end
    Dir.mktmpdir("asobi-shortcuts") do |dir|
      File.write(file = File.join(dir, "cases.json"), JSON.generate(input, max_nesting: false))
      out, err, status = capture3_utf8(node, TOOL, PAINT, CHECK, file, *ENV["SHORTCUTS"])
      skip "Chrome could not be driven: #{err.lines.first}" if status.exitstatus == 2
      assert_equal 0, status.exitstatus, err
      JSON.parse(out).each do |name, ways|
        next unless ENV["VERBOSE"]
        puts "", name, ways.map { |way, looks| "  #{way.ljust(5)} #{looks.map { |share, worst| format("%.4f %%, %d", share * 100, worst) }.join(" | ")}" }
      end
    end
  end

  def test_what_is_seen_through
    bow = path([-30, -20], [30, 20], [30, -20], [-30, 20], closed: true)
    dots = circle(12).repeat(12)
    row = ->(gap) { (-3..3).map { |i| square(20).move(right: i * (20 + gap)) }.reduce(:+).colored(:navy).rotate(17) }
    tell = {
      "dots that overlap" => circle(6).repeat(30).in_ring(25).colored(:teal).opacity(0.4),
      "petals that meet" => petal(60, 24).repeat(12).in_fan.colored(:crimson).opacity(0.5),
      "in many colours" => dots.in_ring(30).colored(:crimson, :teal, :gold, "#0000ff80").opacity(0.55).spin,
      "all in one place" => circle(40).repeat(6).colored(:navy).opacity(0.5),
      "mirrored" => (petal(90, 40).move(right: 6) + petal(90, 40).move(right: 6).flip.rotate(180)).colored(:teal).opacity(0.5).spin,
      "figures of eight" => (bow + bow.move(right: 10)).scale(2).colored(:teal).opacity(0.5),
      "edges shared" => square(10).repeat(64).in_grid(8).colored(:navy).opacity(0.5).rotate(10),
      "a fill and its line" => star(5, 50).colored(:gold).stroke(:navy, width: 8).fade(from: 0.4, to: 0.6),
      "through a hole" => dots.in_ring(20).colored(:tomato, :teal).repeat(2).in_row(gap: 5).animate(2) { |s, t| s.rotate(90 * t).opacity(1 - t * t) }.one_by_one.trail(2)
    }
    same = {
      "a figure of eight" => bow.scale(2).colored(:teal).fade(from: 0.4, to: 0.6),
      "a star's line" => star(5, 60).outlined(:navy, width: 6).fade(from: 0.4, to: 0.6),
      "half a unit apart" => row[0.5].opacity(0.5), "a unit apart" => row[1].opacity(0.5), "two units apart" => row[2].opacity(0.5),
      "dots apart" => circle(5).repeat(12).in_ring(40).colored(:crimson, :teal, :gold, "#0000ff80").opacity(0.55).spin,
      "petals apart" => petal(30, 4).move(up: 56).repeat(26).in_fan.colored(:deeppink).opacity(0.6).spin,
      "lines apart" => (0...20).map { |i| path([0, 0], [0, 40]).move(up: 60).rotate(i * 18) }.reduce(:+).outlined(:navy, width: 1).opacity(0.5).rotate(5),
      "a letter each" => %w[a é が].each_with_index.map { |s, i| text(s, size: 60).colored(:navy).move(right: 60 * i - 60).fade(from: 0.4, to: 0.6) }.reduce(:+)
    }
    frames = SIZES.flat_map { |size| [0.4, 1.37, 2.9].map { |t| { size:, t:, look: true } } }
    got = compare({ **tell, **same }.transform_values { |picture| [picture, frames] })
    got.each { |name, ways| assert_operator ways["taken"].map(&:first).max, :<, 0.0002, name }
    tell.each_key { |name| assert_operator got[name]["blind"].map(&:first).max, :>, 0.002, "#{name}: a mistake would show" }
  end

  # 300 letters and words, each at an angle of its own.
  def letters(color = :navy, &)
    (0...300).map do |i|
      letter = text(%w[a s obi あそび 🎆 É][i % 6], size: 15).colored(color).rotate(i * 7.3).move(right: i % 20 * 18 - 171, down: i / 20 * 18 - 126)
      block_given? ? yield(letter, i) : letter
    end.reduce(:+)
  end

  def test_letters_that_stay_and_letters_that_move
    dot = circle(8).colored(:tomato).orbit(radius: 60, every: 2)
    drive = ->(size, *seconds) { seconds.map { |s| { size:, drive: [s], look: true } } }
    rest = ->(size, n, **how) { [{ size:, **how }] * (n - 1) + [{ size:, **how, look: true }] }
    got = compare(SIZES.each_with_object({}) do |size, cases|
      side = size.map { |v| v * 5 / 4 }
      cases["still, #{size}"] = [letters + dot, (0..5).map { |i| { size:, t: i / 60.0, look: i > 2 } }]
      cases["moving off and back, #{size}"] = [letters.drift(right: 21, down: 13, every: 2).when_clicked,
                                              rest[size, 5, drive: [0]] + drive[size, 0.1, 0.3, 0.7] + rest[size, 5, drive: [1]] + drive[size, 1.6] + rest[size, 5, drive: [0]]]
      cases["another size, #{size}"] = [letters, rest[size, 5] + rest[side, 1] + rest[side, 4] + rest[size, 1] + rest[size, 4]]
      cases["two pictures, #{size}"] = [[letters, letters(:crimson).rotate(3)], (0..11).map { |i| { of: i % 2, size:, look: i > 7 } }]
      cases["seen through as one, #{size}"] = [letters("#00008080").scale(0.7).move(right: 40, down: 20).opacity(0.5) + dot, (0..5).map { |i| { size:, t: i / 60.0, look: i > 2 } }]
      cases["each fading, #{size}"] = [letters { |letter, i| letter.fade(from: 0.2, every: 1 + i % 7 / 3.0) }, (0..5).map { |i| { size:, t: i / 7.0, look: i > 2 } }]
    end)
    got.each { |name, ways| assert_operator ways["taken"].map(&:first).max, :<, 0.001, name }
    got.each { |name, ways| assert_operator ways["blind"].map(&:first).max, :>, 0.02, "#{name}: a mistake would show" if name =~ /moving|another/ }
  end
end
