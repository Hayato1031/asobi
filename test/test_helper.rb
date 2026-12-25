# frozen_string_literal: true

ENV["ASOBI_LIVE"] = "0"

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "asobi"
require "minitest/autorun"
require "open3"
require_relative "../tools/canvas/whole"

module AsobiTestHelper
  # Run a block with the message language fixed, then restore it.
  def in_language(lang)
    Asobi.language = lang
    yield
  ensure
    Asobi.language = :en
  end

  # Open3.capture3 with its output read as UTF-8, whatever the shell's locale
  # (Open3 tags it with the default external encoding, US-ASCII under LANG=C).
  def capture3_utf8(*args, **opts)
    out, err, status = Open3.capture3(*args, **opts)
    [out.force_encoding(Encoding::UTF_8), err.force_encoding(Encoding::UTF_8), status]
  end

  # A file among a built site's parts, its scripts and styles: they are in
  # assets/VERSION/ (AsobiSite::Builder#write_parts), the only folder there.
  def part(name, out = @out)
    folders = Dir.glob(File.join(out, "assets", "*/"))
    assert_equal 1, folders.size, "one folder of parts"
    File.join(folders.first, name)
  end

  def read_part(name, out = @out) = File.read(part(name, out), encoding: "UTF-8")

  # Run a block with Asobi::Reel.default_renderer set, then restore it.
  # A test about the SVG reel says :svg, so it stays one whatever the
  # default is (DESIGN.md section 16).
  def with_renderer(renderer)
    before = Asobi::Reel.default_renderer
    Asobi::Reel.default_renderer = renderer
    yield
  ensure
    Asobi::Reel.default_renderer = before
  end
  module_function :with_renderer

  # The frames parts of a Canvas reel written out: each the list of its
  # frames, each frame the list of its nodes (tools/canvas/whole.rb reads
  # items and tracks back, with nothing of asobi's); and how many frames
  # each has.
  def whole_frames(reel) = WholeReel.of(reel)["frames"]
  def frame_counts(reel) = whole_frames(reel).map(&:size)

  def assert_close(expected, actual, delta = 1e-6)
    assert_in_delta expected, actual, delta
  end

  def assert_box(box, x0, y0, x1, y1, delta = 1e-6)
    assert_in_delta x0, box.x0, delta, "x0"
    assert_in_delta y0, box.y0, delta, "y0"
    assert_in_delta x1, box.x1, delta, "x1"
    assert_in_delta y1, box.y1, delta, "y1"
  end
end

class Minitest::Test
  include AsobiTestHelper

  # Every test starts afresh: nothing shown or played, at 120 bpm. What a
  # sketch showed and played stays until the next run (by design), so
  # without this a test sees what an earlier one left: at 120 bpm even
  # after a test that said bpm 140 outside a sketch, and no song from a
  # test that played one from a folder it then deleted (a saved .html
  # would try to put that gone song inside). Here, not in setup, so a
  # test class with its own setup cannot skip it.
  def before_setup
    super
    Asobi::Sketch.forget
  end

  def setup
    Asobi.language = :en
  end
end
