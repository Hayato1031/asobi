# frozen_string_literal: true

require "test_helper"

# What asobi remembers between pictures stays small, however long a live
# session runs: the ids of definitions (SVG.id_for) and the colours of
# gradients (Drawing.colors).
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
