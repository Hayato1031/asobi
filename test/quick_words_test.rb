# frozen_string_literal: true

require "test_helper"

# The words take a short way for everyday numbers and asobi's own still
# pictures (DESIGN.md section 18). Whichever way they go, the answer, and
# the error, is the same.
class QuickWordsTest < Minitest::Test
  Many = Asobi::Many
  Styled = Asobi::Styled

  # A number class of one's own, which knows only what it must.
  class Metres < Numeric
    def initialize(size)
      super()
      @size = size
    end

    def finite? = true
    def to_f = @size.to_f
    def <=>(other) = to_f <=> other.to_f
    def coerce(other) = [other.to_f, to_f]
    def inspect = "#{@size}m"
    %i[+ - * / %].each { |sum| define_method(sum) { |other| Metres.new(to_f.public_send(sum, other.to_f)) } }
  end

  # Each word with one number, between 0 and 1 so that opacity takes it too.
  WORDS = {
    "move(right:)" => ->(n) { square.move(right: n) },
    "move(left:, down:)" => ->(n) { square.move(left: n, down: 3) },
    "move(up:)" => ->(n) { square.move(up: n) },
    "rotate" => ->(n) { rect.rotate(n) },
    "rotate(around:)" => ->(n) { rect.rotate(n, around: :bottom) },
    "scale" => ->(n) { rect.scale(n) },
    "scale(width:)" => ->(n) { rect.scale(width: n) },
    "scale(from:)" => ->(n) { rect.scale(height: n, from: :top) },
    "opacity" => ->(n) { circle.opacity(n) },
    "outlined" => ->(n) { circle.outlined(:gold, width: n) },
    "stroke" => ->(n) { circle.colored(:red).stroke(:gold, width: n) },
    "glowing" => ->(n) { circle.glowing(n) },
    "circle" => ->(n) { circle(n) },
    "circle(radius:)" => ->(n) { circle(radius: n) },
    "ellipse" => ->(n) { ellipse(n, 3) },
    "rect" => ->(n) { rect(3, n) },
    "square" => ->(n) { square(n) },
    "star" => ->(n) { star(5, 3, inner: n) },
    "line" => ->(n) { line(n) },
    "path" => ->(n) { path([0, n], [20, 3], [n, 9]) },
    "path(smooth:)" => ->(n) { path([0, n], [20, 3], [n, 9], closed: true, smooth: true) },
    "hsl" => ->(n) { circle.colored(hsl(n, n, n)) },
    "noise" => ->(n) { noise(n, 3, n, seed: 4) },
    "noise(loop:)" => ->(n) { noise(n, loop: n, seed: 4) }
  }.freeze

  def test_other_numbers_answer_as_a_float_does
    WORDS.each do |word, make|
      expected = instance_exec(0.5, &make)
      [1/2r, Metres.new(0.5)].each { |n| assert_equal expected, instance_exec(n, &make), "#{word} with #{n.inspect}" }
      whole = instance_exec(1, &make)
      [1.0, 1r, Metres.new(1)].each { |n| assert_equal whole, instance_exec(n, &make), "#{word} with #{n.inspect}" }
    end
  end

  # (A value stands for a number there, except in noise: value_words_test.rb.)
  def test_what_is_no_number_teaches
    WORDS.each do |word, make|
      [Float::NAN, Float::INFINITY, Complex(1, 0), "3", :three, [3], by(:slider, :size)].each do |wrong|
        next if word.start_with?("path") && wrong.is_a?(Array) # path's own errors: see shapes_test.rb
        next if wrong.is_a?(Asobi::Value) && !word.start_with?("noise")

        error = assert_raises(TypeError, ArgumentError, "#{word} with #{wrong.inspect}") { instance_exec(wrong, &make) }
        assert_includes error.message, word[/\w+/], "#{word} with #{wrong.inspect}"
      end
    end
  end

  # The first thing wrong, in the order of the words, is what is said.
  def test_the_first_wrong_number_is_named
    error = assert_raises(TypeError) { circle.move(down: "a", left: nil) }
    assert_equal "move needs a number for left, like move(right: 10, up: 5). You gave nil.", error.message
    error = assert_raises(TypeError) { circle.scale(width: 2, height: "b") }
    assert_equal "scale needs a number for height, like scale(width: 2, height: 1). You gave \"b\".", error.message
    error = assert_raises(ArgumentError) { circle.rotate(3, around: :middle) }
    assert_includes error.message, "rotate needs around: to be a point of the picture"
    assert_raises(ArgumentError) { circle.colored(:nope, all: 1) }.then { |e| assert_includes e.message, "all:" }
  end

  # --- a picture made the short way is the same value -------------------------

  def test_the_words_make_what_new_makes
    dot = circle(3)
    many = Many.new([dot, square])
    {
      dot.colored(:red) => Styled.new(dot, { fill: "red" }),
      dot.colored("#ABC").opacity(0.5) => Styled.new(dot, { fill: "#ABC", opacity: 0.5 }),
      dot.opacity(1).colored(:red) => Styled.new(dot, { fill: "red", opacity: 1.0 }),
      dot.outlined(:gold, width: 2) => Styled.new(dot, { fill: "none", stroke: "gold", stroke_width: 2.0 }),
      dot.outlined.colored(:red) => Styled.new(dot, { fill: "none", stroke: "red", stroke_width: 1.0 }),
      dot.opacity(0.5).stroke(:gold) => Styled.new(dot, { stroke: "gold", stroke_width: 1.0, opacity: 0.5 }),
      dot + square => many,
      square.on(dot) => many,
      dot.under(square) => many,
      dot * 3 => Many.new([dot] * 3),
      (dot + square).colored(:red) => Many.new([dot, square], { fill: "red" }),
      (dot + square).move(right: 2) => Many.new([dot.move(right: 2), square.move(right: 2)]),
      (dot + square).colored(:red)[0..0] => Many.new([dot], { fill: "red" })
    }.each do |short, long|
      assert_equal long, short
      assert short.eql?(long) && short.hash == long.hash, short.inspect
      assert_equal long.inspect, short.inspect
      assert_equal long.svg, short.svg
      assert short.frozen? && short.style.frozen?, short.inspect
      assert short.items.frozen? if short.is_a?(Many)
    end
  end

  # Your own Styled.new and Many.new clean what they are given, and neither
  # freeze it nor follow it when it changes.
  def test_new_still_cleans
    look = { opacity: 0.5, fill: "red", zoom: 3, spread: 4 }
    styled = Styled.new(art: circle, style: look)
    assert_equal({ fill: "red", opacity: 0.5 }, styled.style)
    assert_equal %i[fill opacity], styled.style.keys, "in the order the SVG writes them"
    assert_equal styled, Styled[circle, look]
    look[:fill] = "blue"
    assert_equal "red", styled.style[:fill]

    list = [circle, 3, "a", nil]
    many = Many.new(list)
    assert_equal [circle, circle(3), text("a"), nothing], many.items
    assert_equal many, Many[items: list]
    pictures = [circle, square]
    many = Many.new(pictures, look)
    assert_equal({ fill: "blue", opacity: 0.5 }, many.style)
    pictures << star
    assert_equal 2, many.size
    assert_equal Many.new([circle, circle(5)]), Many.new([10, 5].to_set)

    assert_raises(ArgumentError) { Styled.new(circle) }
    assert_raises(ArgumentError) { Styled.new(circle, {}, 3) }
    assert_raises(ArgumentError) { Many.new }
    assert_raises(TypeError) { Many.new([Object.new]) }
  end

  # --- who may not take the short way -----------------------------------------

  class Leaf
    include Asobi::Art
    def to_art = ellipse(4, 9).colored(:green)
  end

  Seed = Struct.new(:size) do
    include Asobi::Art
    def to_art = circle(size)
  end

  def test_things_with_a_to_art_of_their_own
    leaf = ellipse(4, 9).colored(:green)
    assert_equal leaf + circle(2), Leaf.new + Seed.new(2)
    assert_equal circle(2) + leaf, circle(2) + Leaf.new
    assert_equal leaf + circle(2), Seed.new(2).on(Leaf.new)
    assert_equal leaf.move(right: 3), Leaf.new.move(right: 3)
    assert_equal circle(2).colored(:red), Seed.new(2).colored(:red)
    assert_equal leaf.opacity(0.5), Leaf.new.opacity(0.5)
    assert_equal circle(2) * 3, Seed.new(2) * 3
    assert_equal circle(2) + circle(10), Seed.new(2) + 10
    assert_equal circle(2) + text("hi"), circle(2) + "hi"
    assert_equal [leaf, circle(2)], Many.new([Leaf.new, Seed.new(2)]).items
  end

  def test_pictures_in_motion
    spinning = square.spin
    [spinning + circle, circle + spinning, circle.on(spinning), circle.beside(spinning), spinning.move(right: 3),
     spinning.colored(:red), spinning.rotate(3), spinning.scale(2), spinning.opacity(0.4), spinning.outlined, spinning * 2].each do |art|
      assert_kind_of Asobi::Motion, art
    end
    assert_equal circle + spinning.at(0.3), (circle + spinning).at(0.3)
    assert_equal spinning.at(0.3).colored(:red).move(right: 2), spinning.colored(:red).move(right: 2).at(0.3)
  end
end
