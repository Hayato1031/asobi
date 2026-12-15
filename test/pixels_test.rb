# frozen_string_literal: true

require_relative "test_helper"
require "open3"
require "tmpdir"
require "json"

# Runs test/web/pixels.mjs (the pixel comparison tool) on a tiny pair of
# pictures. Skipped without node or Chrome.
class PixelsTest < Minitest::Test
  TOOL = File.expand_path("web/pixels.mjs", __dir__)

  CHROMES = ["/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"].freeze
  NAMES = %w[google-chrome google-chrome-stable chromium chromium-browser].freeze

  def which(name)
    ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, name) }.find { File.executable?(_1) }
  end

  def chrome?
    return File.executable?(ENV["CHROME"]) if ENV["CHROME"]
    CHROMES.any? { File.executable?(_1) } || NAMES.any? { which(_1) }
  end

  def run_tool(*args)
    node = which("node")
    skip "node is not installed" unless node
    skip "Chrome is not installed (set CHROME=/path/to/chrome)" unless chrome?
    out, err, status = Open3.capture3(node, TOOL, *args)
    skip "node cannot run the tool: #{err.lines.first}" if status.exitstatus == 2 && err =~ /WebSocket|fetch/
    [out, err, status]
  end

  def svg(fill, cx)
    %(<svg xmlns="http://www.w3.org/2000/svg" viewBox="-50 -50 100 100"><rect x="-50" y="-50" width="100" height="100" fill="white"/><circle cx="#{cx}" r="30" fill="#{fill}"/></svg>)
  end

  def test_same_picture_matches_and_a_changed_one_does_not
    Dir.mktmpdir("asobi-pixels") do |dir|
      a = File.join(dir, "a.svg")
      b = File.join(dir, "b.svg")
      File.write(a, svg("crimson", 0))
      File.write(b, svg("crimson", 4))
      report = File.join(dir, "r.html")

      out, err, status = run_tool(a, a, "--size", "128x128", "--report", report)
      assert_equal 0, status.exitstatus, err
      same = JSON.parse(out)
      assert_equal 0, same["maxDiff"]
      assert_equal 0, same["overThreshold"]
      assert File.read(report).include?("PASS")

      out, err, status = run_tool(a, b, "--size", "128x128", "--report", report)
      assert_equal 1, status.exitstatus, err
      moved = JSON.parse(out)
      assert_operator moved["overThreshold"], :>, 0
      assert_operator moved["maxDiff"], :>, 100
      assert_equal false, moved["passed"]
      assert File.read(report).include?("FAIL")
    end
  end

  # The Canvas painter keeps its layers from picture to picture, as big as the
  # biggest it needed. A picture paints the same after a bigger one: a layer is
  # cut at the size it is used at, as a canvas that size cuts (where a canvas
  # cuts a curve moves the curve's pixels).
  def test_a_canvas_reel_paints_the_same_after_a_bigger_picture
    rings = (1..12).map { |i| ring(i * 6, 1.5) }.reduce(:+).colored(from: :cyan, to: :deeppink, angle: 30)
    Dir.mktmpdir("asobi-pixels") do |dir|
      file = File.join(dir, "rings.canvas.json")
      File.write(file, Asobi::Reel.json(Asobi::Reel.of(rings, renderer: :canvas, paper: [100, 60], on: "#05040c")))
      out, err, status = run_tool("canvas:#{file}", "canvas:#{file}", "--size", "128x128", "--between", "2", "--report", File.join(dir, "r.html"))
      assert_includes [0, 1], status.exitstatus, err
      assert_equal 0, JSON.parse(out)["maxDiff"], "the rings, after they were painted twice as big"
    end
  end

  def test_reel_frame_matches_itself
    Dir.mktmpdir("asobi-pixels") do |dir|
      reel = File.join(dir, "reel.json")
      File.write(reel, JSON.generate("frames" => [%(<circle r="20" fill="teal"/>), %(<circle r="30" fill="teal"/>)],
                                     "fps" => 30, "view" => [-50, -50, 100, 100], "background" => "#101018"))
      out, err, status = run_tool("#{reel}@1", "#{reel}@1", "--size", "96x96", "--report", File.join(dir, "r.html"))
      assert_equal 0, status.exitstatus, err
      assert_equal 0, JSON.parse(out)["maxDiff"]
      _, _, status = run_tool("#{reel}@0", "#{reel}@1", "--size", "96x96", "--report", File.join(dir, "r2.html"))
      assert_equal 1, status.exitstatus
    end
  end
end
