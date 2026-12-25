# frozen_string_literal: true

require "test_helper"

# What asobi remembers between pictures stays small, however long a live
# session runs: the ids of definitions (SVG.id_for), the colours of
# gradients (Drawing.colors) and how CSS writes a colour (Color.css).
class CachesTest < Minitest::Test
  # FNV-1a on 64 bits, byte by byte: the ids SVG.id_for must give.
  def fnv(body)
    h = 0xcbf29ce484222325
    body.each_byte { |b| h = ((h ^ b) * 0x100000001b3) & 0xffffffffffffffff }
    "asobi-#{h.to_s(36)}"
  end

  def svg = Asobi::SVG
  def long = svg.instance_variable_get(:@long)
  def long_bytes = long.keys.sum(&:bytesize)

  def test_ids_are_the_same_for_short_and_long_definitions
    ["", "<g/>", "<linearGradient>#{"x" * 300}</linearGradient>", "<g>#{"<circle r=\"1\"/>" * 200}</g>",
     "<g>#{"é" * 900}</g>"].each do |body|
      assert_equal fnv(body), svg.id_for(body)
      assert_equal fnv(body), svg.id_for(body.dup), "asked again"
    end
  end

  def test_long_definitions_are_kept_only_up_to_a_few_megabytes
    20.times do |i|
      body = "<g>#{i}#{"<path d=\"M 0 0 L 1 1\"/>" * 12_000}</g>" # about 270 KB each, 5.4 MB in all
      assert_operator body.bytesize, :>, Asobi::SVG::LONG
      assert_equal fnv(body), svg.id_for(body)
      assert_operator long_bytes, :<=, Asobi::SVG::LONG_BYTES
    end
    # The short ones are kept apart, as before.
    refute(svg.instance_variable_get(:@ids).keys.any? { _1.bytesize > Asobi::SVG::LONG })
  end

  # A moving kaleidoscope: every frame shares a new picture, with ids that
  # are what its content says.
  def test_a_moving_kaleidoscope_keeps_its_ids
    motion = petal(30, 12).repeat(24).in_fan.colored(:crimson, :navy).spin(every: 1).kaleidoscope(6)
    frames = Asobi::Reel.of(motion, renderer: :svg)["frames"]
    assert_equal 30, frames.size
    [0, 7, 29].each do |i|
      inside = motion.at(i / 30.0).items.first.art.art # the picture every slice shares
      _, rest = Asobi::SVG::Writer.split_defs(Asobi::SVG.fragment(inside))
      body = "<g>#{rest}</g>"
      assert_operator body.bytesize, :>, Asobi::SVG::LONG
      assert_includes frames[i], %(<g id="#{fnv(body)}">)
      assert_equal 12, frames[i].scan(%(<use href="##{fnv(body)}"/>)).size
    end
    assert_operator long_bytes, :<=, Asobi::SVG::LONG_BYTES
  end

  def test_gradient_colours_are_kept_only_up_to_a_number_of_pairs
    colors = Asobi::Drawing.instance_variable_get(:@colors)
    first = Asobi::Drawing.colors(:black, :red)
    assert_same first, Asobi::Drawing.colors(:black, :red), "remembered"
    # One from-colour shading to ever new colours (a hue that moves).
    (Asobi::Drawing::PAIRS + 500).times do |i|
      Asobi::Drawing.colors(:black, format("#%06x", i * 97))
      table = Asobi::Drawing.instance_variable_get(:@colors)
      assert_operator table.sum { |_, inner| inner.size }, :<=, Asobi::Drawing::PAIRS
    end
    refute_same colors, Asobi::Drawing.instance_variable_get(:@colors), "started afresh once full"
    assert_equal %w[#000000 #ff0000], Asobi::Drawing.colors("#000000", "#ff0000").first(1) + Asobi::Drawing.colors("#000000", "#ff0000").last(1)
    assert_equal first, Asobi::Drawing.colors(:black, :red)
  end

  # --- how CSS writes a colour (Color.css) -----------------------------------

  def css(value) = Asobi::Color.css(value)
  def remembered = Asobi::Color.instance_variable_get(:@css)

  def test_a_colour_is_worked_out_once
    [:Crimson, "dark_orange", " #FF0066 ", "hsl(10, 20%, 30%)", "rgb(1, 2, 3)", :transparent].each do |color|
      assert_same css(color), css(color)
      assert_predicate css(color), :frozen?
      assert_equal Asobi::Color.checked(color), css(color)
    end
    assert_equal ["crimson", "darkorange", "#FF0066"], [css(:Crimson), css("dark_orange"), css(" #FF0066 ")]
  end

  # The String that was given may be written over afterwards.
  def test_a_colour_string_that_changes_later
    color = +"red"
    dot = circle.colored(color)
    color.replace("#0000ff")
    assert_equal "red", dot.style[:fill]
    assert_equal "#0000ff", circle.colored(color).style[:fill]
    assert_equal "red", css("red")
    color << "0"
    assert_raises(ArgumentError) { circle.colored(color) }
    assert_equal "#0000ff", css("#0000ff")
  end

  def test_hsl_gives_a_string_of_your_own
    color = hsl(200)
    color.sub!("200", "300")
    assert_equal "hsl(300, 70%, 50%)", color
    assert_equal "hsl(200, 70%, 50%)", hsl(200)
    assert_equal "hsl(200, 70%, 50%)", css("hsl(200, 70%, 50%)")
  end

  def test_colours_are_remembered_only_up_to_a_number
    (Asobi::Color::KEPT + 500).times do |i|
      color = format("#%06x", i)
      assert_equal color, css(color)
      hsl(i * 0.01)
      assert_operator remembered.size, :<=, Asobi::Color::KEPT
    end
    assert_equal "crimson", css(:crimson)
  end

  def test_an_unknown_colour_is_not_remembered
    before = remembered.size
    2.times do
      ["#ggg", :nocolour, "", 3, [:red]].each { |color| assert_raises(ArgumentError) { css(color) } }
    end
    assert_equal before, remembered.size
  end

  # A String of your own class may say something else each time.
  def test_only_symbols_and_plain_strings_are_remembered
    said = %w[red blue]
    mood = Class.new(String) { define_method(:to_s) { said.shift } }.new("a mood")
    assert_equal %w[red blue], [css(mood), css(mood)]
  end

  # Ruby 3.3's ObjectSpace::WeakMap crashed the garbage collector in the
  # middle of a build (CI, twice: DESIGN.md section 14), so nothing in lib/
  # is remembered through a weak map (WeakRef is one inside). Comments may
  # name them.
  def test_lib_keeps_no_weak_map
    lib = File.expand_path("../lib", __dir__)
    used = Dir.glob(File.join(lib, "**", "*.rb")).flat_map do |path|
      File.foreach(path, encoding: "UTF-8").with_index(1).filter_map do |line, number|
        code = line.sub(/(?:\A|\s)#.*/, "")
        "#{path.delete_prefix("#{lib}/")}:#{number}: #{line.strip}" if code.match?(/\bWeak(?:Key)?Map\b|\bWeakRef\b|weakref/)
      end
    end
    assert_empty used, "lib/ uses a weak map"
  end
end
