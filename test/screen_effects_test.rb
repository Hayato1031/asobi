# frozen_string_literal: true

require_relative "test_helper"
require "open3"
require "tmpdir"

# The screen effects of a Canvas reel (lib/asobi/web/screen.js, DESIGN.md section 16,
# "④ の細部"). test/web/screen-check.mjs checks them in headless Chrome against a
# reference written in plain JS; skipped without node, Chrome or WebGL.
class ScreenEffectsTest < Minitest::Test
  SCREEN = File.expand_path("../lib/asobi/web/screen.js", __dir__)
  CHECK = File.expand_path("web/screen-check.mjs", __dir__)
  LOOK = File.expand_path("web/screen-look.mjs", __dir__)

  CHROMES = ["/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"].freeze
  NAMES = %w[google-chrome google-chrome-stable chromium chromium-browser].freeze

  def which(name)
    ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, name) }.find { File.executable?(_1) }
  end

  def chrome?
    return File.executable?(ENV["CHROME"]) if ENV["CHROME"]
    CHROMES.any? { File.executable?(_1) } || NAMES.any? { which(_1) }
  end

  # Runs a tool; skips when node, Chrome or WebGL is missing (exit 2 or 3).
  def run_tool(*args)
    node = which("node")
    skip "node is not installed" unless node
    skip "Chrome is not installed (set CHROME=/path/to/chrome)" unless chrome?
    out, err, status = capture3_utf8(node, *args)
    skip "Chrome could not be driven: #{err.lines.first}" if status.exitstatus == 2
    skip "no WebGL in this Chrome" if status.exitstatus == 3
    [out, err, status]
  end

  def test_the_effects_match_the_reference
    out, err, status = run_tool(CHECK)
    failed = out.lines.grep(/\AFAIL/)
    assert_equal 0, status.exitstatus, "#{failed.join}#{err}"
    assert_empty failed
    assert_match(/^ok +the other order/, out)
    assert_match(/^ok +a lost context/, out)
    assert_match(/^ok +calm: the pattern changes at most twice a second/, out)
  end

  # The look tool paints a reel's frame with effects into a PNG.
  def test_the_look_tool_writes_a_picture
    picture = circle(30).colored(:deeppink).spin
    Dir.mktmpdir("asobi-screen") do |dir|
      reel = File.join(dir, "reel.json")
      png = File.join(dir, "look.png")
      File.write(reel, Asobi::Reel.json(Asobi::Reel.of(picture, renderer: :canvas)))
      _, err, status = run_tool(LOOK, reel, "0.5", "crt=0.6,glitch=0.5", png, "160", "90")
      assert_equal 0, status.exitstatus, err
      bytes = File.binread(png)
      assert_equal "\x89PNG".b, bytes[0, 4]
      assert_equal [160, 90], bytes[16, 8].unpack("NN")
      _, err, status = run_tool(LOOK, reel, "0.5", "sparkle=1", png)
      assert_equal 1, status.exitstatus, "an unknown effect"
      assert_match(/sparkle/, err)
    end
  end

  # The site's Content-Security-Policy allows no eval and no blob: worker, and the
  # shaders are fixed text (only numbers come from the reel).
  def test_screen_js_runs_under_the_sites_policy
    src = File.read(SCREEN)
    %w[eval( Function( Worker( Blob( createObjectURL importScripts].each do |word|
      refute_includes src, word, "screen.js must not use #{word}"
    end
    assert_operator src.bytesize, :<, 20_000
  end
end
