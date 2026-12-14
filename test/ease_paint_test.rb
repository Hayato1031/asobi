# frozen_string_literal: true

require "test_helper"
require "json"

# The browser painter's ease formulas (paint.js ease and trip; DESIGN.md
# section 16, "⑤ の細部") give the numbers the design lists for :smooth,
# :linear, :snap and :bounce at x = 0.05, 0.125, 0.25, 0.5, 0.75 and 1, read
# back from reels of one word node drawn in Node (test/web/ease-check.mjs):
# a pulse's width and height, out and back; a spin's angle; a flash; three
# colours going round. Skipped without node.
class EasePaintTest < Minitest::Test
  include AsobiTestHelper

  PAINT = File.expand_path("../lib/asobi/web/paint.js", __dir__)
  REEL_CHECK = File.expand_path("../lib/asobi/web/check.js", __dir__)
  CHECK = File.expand_path("web/ease-check.mjs", __dir__)

  def node
    found = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
    found || skip("node is not installed")
  end

  def test_the_painter_s_ease_numbers_are_the_designs
    out, err, status = capture3_utf8(node, CHECK, PAINT, REEL_CHECK)
    assert status.success?, err
    got = JSON.parse(out)
    assert_operator got["checks"], :>=, 100
    assert_empty got["failures"], "the first differences:\n#{got["failures"].join("\n")}"
  end
end
