# frozen_string_literal: true

require "test_helper"

class ColorTest < Minitest::Test
  def test_names
    assert_operator Asobi::Color::NAMES.size, :>=, 147
    assert_equal [220, 20, 60], Asobi::Color.rgb(:crimson)
    assert_equal [102, 51, 153], Asobi::Color.rgb("RebeccaPurple")
  end

  # Looking for a name like it takes longer with every letter, and longer: a
  # hundred thousand of them took seconds.
  def test_a_name_far_too_long_teaches_at_once
    started = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)
    assert_raises(ArgumentError) { Asobi::Color.css("#" + "f" * 200_000) }
    assert_operator Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) - started, :<, 1
    assert_includes assert_raises(ArgumentError) { Asobi::Color.css("lightgoldenrodyelow") }.message, "lightgoldenrodyellow"
  end

  def test_codes
    assert_equal [255, 0, 102], Asobi::Color.rgb("#ff0066")
    assert_equal [255, 0, 102], Asobi::Color.rgb("#f06")
    assert_equal [255, 0, 0], Asobi::Color.rgb("hsl(0, 100%, 50%)")
    assert_equal [0, 0, 255], Asobi::Color.rgb(Asobi::Color.hsl(240, 100, 50))
    assert_equal [10, 20, 30], Asobi::Color.rgb("rgb(10, 20, 30)")
    assert_equal [128, 128, 128], Asobi::Color.rgb("hsl(0, 0%, 50.2%)")
  end

  def test_css
    assert_equal "crimson", Asobi::Color.css(:crimson)
    assert_equal "none", Asobi::Color.css(nil)
    assert_raises(ArgumentError) { Asobi::Color.css("#ggg") }
  end

  def test_hsl_writes_a_colour
    assert_equal "hsl(200, 70%, 50%)", Asobi::Color.hsl(200)
    assert_equal "hsl(350, 0%, 100%)", Asobi::Color.hsl(-10, -5, 120)
    assert_equal "hsl(20.123, 33.3%, 0%)", Asobi::Color.hsl(380.1234, 33.3, -0.0)
    assert_equal "hsl(0.5, 12.5%, 0.1%)", Asobi::Color.hsl(Rational(1, 2), Rational(25, 2), Rational(1, 10))
    [[200], [359.9999], [0.0004, 0.001, 1e-9], [-1e-9, 99.9996, 1e300], [2**70, -2**70, 0.5]].each do |numbers|
      color = Asobi::Color.hsl(*numbers)
      assert_equal color, Asobi::Color.checked(color), numbers.inspect
      assert_equal color, Asobi::Color.css(color), numbers.inspect
    end
    error = assert_raises(TypeError) { Asobi::Color.hsl(1, "2", 3) }
    assert_equal "hsl needs a number for saturation, like hsl(200, 70, 50). You gave \"2\".", error.message
    assert_raises(TypeError) { Asobi::Color.hsl(Float::NAN) }
  end

  def test_mix
    assert_equal "#000000", Asobi::Color.mix(:black, :white, 0)
    assert_equal "#ffffff", Asobi::Color.mix(:black, :white, 1)
    assert_equal "#636363", Asobi::Color.mix(:black, :white, 0.5) # Oklab's middle gray, as CSS color-mix(in oklab)
    assert_equal "#ff0000", Asobi::Color.mix("#ff0000", :blue, -1)
    assert_equal "#b100d0", Asobi::Color.mix(:red, "hsl(240, 100%, 50%)", 0.5) # not the dull #800080
    assert_match(/\Argba\(/, Asobi::Color.mix(:transparent, :black, 0.5))
  end

  # --- mixing in Oklab -------------------------------------------------------

  # Oklab worked out here on its own (Björn Ottosson's numbers), so the
  # tests do not take the library's word for it.
  def oklab(color)
    r, g, b = Asobi::Color.rgb(color).map do |v|
      c = v / 255.0
      c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055)**2.4
    end
    l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
    m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
    s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
    [0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
     1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
     0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s]
  end

  def chroma(color) = Math.hypot(*oklab(color)[1, 2])
  def hue(color) = Math.atan2(oklab(color)[2], oklab(color)[1]) * 180 / Math::PI

  # The old way: halfway between the sRGB numbers.
  def plain_middle(a, b) = format("#%02x%02x%02x", *Asobi::Color.rgb(a).zip(Asobi::Color.rgb(b)).map { |x, y| ((x + y) / 2.0).round })

  def test_oklab_matches_the_published_values
    { white: [1.0, 0.0, 0.0], red: [0.627955, 0.224863, 0.125846], lime: [0.866440, -0.233888, 0.179498],
      blue: [0.452014, -0.032457, -0.311528] }.each do |name, expected|
      expected.zip(Asobi::Color.oklab(name)).each { |e, got| assert_in_delta e, got, 1e-5, name.to_s }
    end
    assert_nil Asobi::Color.oklab(:none)
  end

  def test_the_ends_are_the_colours_themselves
    assert_equal "#dc143c", Asobi::Color.mix(:crimson, :navy, 0)
    assert_equal "#dc143c", Asobi::Color.mix(:crimson, :navy, -2)
    assert_equal "#000080", Asobi::Color.mix(:crimson, :navy, 1)
    assert_equal "#000080", Asobi::Color.mix(:crimson, :navy, 3)
    assert_equal "#ff0066", Asobi::Color.mix("#f06", "hsl(120, 50%, 50%)", 0.0)
    assert_equal "rgba(10, 20, 30, 0.5)", Asobi::Color.mix("rgba(10, 20, 30, 0.5)", :red, 0)
    assert_equal "rgba(0, 0, 0, 0)", Asobi::Color.mix(:red, :transparent, 1)
  end

  def test_opacity_goes_in_a_straight_line
    (1..9).each do |i|
      t = i / 10.0
      assert_equal "rgba(255, 0, 0, #{Asobi.fmt(1 - t)})", Asobi::Color.mix(:red, :transparent, t)
    end
    assert_equal "rgba(0, 0, 0, 0.5)", Asobi::Color.mix(:transparent, :black, 0.5)
    assert_match(/, 0\.75\)\z/, Asobi::Color.mix("rgba(0, 0, 255, 0.5)", :red, 0.5))
  end

  # As CSS mixes see-through colours (premultiplied): a colour counts as
  # much as it is opaque, so fading to transparent never darkens.
  def test_see_through_colours_never_pass_through_black
    assert_equal "rgba(255, 0, 0, 0.5)", Asobi::Color.mix(:transparent, :red, 0.5)
    assert_equal "rgba(255, 255, 255, 0.25)", Asobi::Color.mix(:white, :transparent, 0.75)
    assert_match(/\Argba\(\d+, \d+, \d+, 0\)\z/, Asobi::Color.mix(:transparent, "rgba(255, 0, 0, 0)", 0.5)) # nothing to see
    # the opaque end counts more: the middle of red and see-through blue is nearer red
    r, _, b = Asobi::Color.rgba(Asobi::Color.mix(:red, "rgba(0, 0, 255, 0.5)", 0.5))
    assert_operator r, :>, b
  end

  def test_the_middle_of_two_vivid_colours_stays_vivid
    # The spec's two: in sRGB, blue and yellow meet in plain gray.
    assert_in_delta 0.0, chroma(plain_middle(:blue, :yellow)), 1e-3
    assert_operator chroma(Asobi::Color.mix(:blue, :yellow, 0.5)), :>, 0.1
    assert_operator chroma(Asobi::Color.mix(:cyan, :hotpink, 0.5)), :>, 1.3 * chroma(plain_middle(:cyan, :hotpink))
    # Opposite colours (magenta and lime are 186 degrees apart in Oklab)
    # do not meet in gray either, nor do red and lime in dark olive.
    assert_operator chroma(Asobi::Color.mix(:magenta, :lime, 0.5)), :>, 0.15
    assert_operator chroma(Asobi::Color.mix(:red, :lime, 0.5)), :>, chroma(plain_middle(:red, :lime))
    assert_operator oklab(Asobi::Color.mix(:red, :lime, 0.5))[0], :>, oklab(plain_middle(:red, :lime))[0] + 0.1
    # and all the way along, not only in the middle (the plain middles are 0.0 and 0.078)
    (1..19).each do |i|
      assert_operator chroma(Asobi::Color.mix(:blue, :yellow, i / 20.0)), :>, 0.1, "blue to yellow at #{i / 20.0}"
      assert_operator chroma(Asobi::Color.mix(:cyan, :hotpink, i / 20.0)), :>, 0.09, "cyan to hotpink at #{i / 20.0}"
    end
  end

  # A gray end only fades the other colour in: white to navy is blue all
  # the way, with no other hue on the way.
  def test_a_gray_end_keeps_the_other_hue
    navy = hue(:navy)
    (1..9).each { |i| assert_in_delta navy, hue(Asobi::Color.mix(:white, :navy, i / 10.0)), 3, "white to navy at #{i / 10.0}" }
    (1..9).each { |i| assert_in_delta hue(:red), hue(Asobi::Color.mix(:gray, :red, i / 10.0)), 3, "gray to red at #{i / 10.0}" }
  end

  # Oklab's lightness goes up in even steps. (Finer steps than these meet
  # the 256 levels of "#rrggbb": near black, several round to the same.)
  def test_lightness_rises_evenly_from_black_to_white
    lightness = (0..10).map { |i| oklab(Asobi::Color.mix(:black, :white, i / 10.0))[0] }
    lightness.each_cons(2) { |a, b| assert_operator b, :>, a }
    lightness.each_with_index { |l, i| assert_in_delta i / 10.0, l, 0.01 }
    fine = (0..100).map { |i| oklab(Asobi::Color.mix(:black, :white, i / 100.0))[0] }
    fine.each_cons(2) { |a, b| assert_operator b, :>=, a }
    assert_equal 0.0, chroma(Asobi::Color.mix(:black, :white, 0.3)).round(6)
  end

  # There and back through Oklab loses nothing a colour code can show.
  def test_a_colour_mixed_with_itself_stays_itself
    Asobi::Color::NAMES.each_key do |name|
      assert_equal format("#%02x%02x%02x", *Asobi::Color.rgb(name)), Asobi::Color.mix(name, name, 0.5), name
    end
  end

  def test_mixing_is_the_same_every_time_and_both_ways
    first = (0..10).map { |i| Asobi::Color.mix(:cyan, :hotpink, i / 10.0) }
    assert_equal first, (0..10).map { |i| Asobi::Color.mix("cyan", "#ff69b4", i / 10.0) }
    assert_equal first.reverse, (0..10).map { |i| Asobi::Color.mix(:hotpink, :cyan, i / 10.0) }
    assert_equal first, (0..10).map { |i| Asobi::Color.mix(:cyan, :hotpink, i / 10.0) }
  end

  def test_mixing_bad_colours_teaches
    error = assert_raises(ArgumentError) { Asobi::Color.mix(:nocolour, :red, 0.5) }
    assert_includes error.message, "colored(:crimson)"
    assert_raises(ArgumentError) { Asobi::Color.mix(:red, "none", 0.5) }
    in_language(:ja) do
      assert_includes assert_raises(ArgumentError) { Asobi::Color.mix(:red, :nocolour, 0.5) }.message, "知らない色"
    end
  end

  # currentcolor is black in the browser too (Canvas.rgba).
  def test_currentcolor_mixes_as_black
    [0, 0.3, 1].each do |t|
      assert_equal Asobi::Color.mix(:black, :red, t), Asobi::Color.mix(:currentcolor, :red, t)
      assert_equal Asobi::Color.mix(:red, :black, t), Asobi::Color.mix(:red, "CurrentColor", t)
    end
    [[:red], [:red, :blue]].each do |others|
      assert_equal Asobi.circle.shift_color(:black, *others).at(1), Asobi.circle.shift_color(:currentcolor, *others).at(1)
    end
  end
end
