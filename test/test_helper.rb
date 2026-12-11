# frozen_string_literal: true

ENV["ASOBI_LIVE"] = "0"

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "asobi"
require "minitest/autorun"
require "open3"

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
