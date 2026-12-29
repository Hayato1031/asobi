# frozen_string_literal: true

require "test_helper"
require "pp"

# Affine (a matrix) and Box are small classes of our own, because a Data
# takes twice as long to make. They still do all that a Data does.
class GeometryTest < Minitest::Test
  A = Asobi::Affine
  B = Asobi::Box
  ID = Asobi::IDENTITY

  # [the class, the same as a Data, its names, some numbers]
  KINDS = [
    [A, Data.define(:a, :b, :c, :d, :e, :f), %i[a b c d e f], [1.0, 0.5, -0.5, 1, 3.0, -0.0]],
    [B, Data.define(:x0, :y0, :x1, :y1), %i[x0 y0 x1 y1], [-1.0, 2, 3.5, 4.0]]
  ].freeze

  def test_made_by_position_or_by_name
    KINDS.each do |kind, _, names, numbers|
      one = kind.new(*numbers)
      assert_equal numbers, names.map { one.public_send(_1) }
      by_name = names.zip(numbers).to_h
      [kind.new(**by_name), kind.new(**by_name.to_a.reverse.to_h), kind[*numbers], kind[**by_name]].each do |same|
        assert_equal one, same
        assert_equal numbers, names.map { same.public_send(_1) }
      end
      assert_equal names, kind.members
      assert_equal names, one.members
    end
  end

  # What is wrong is said in the words of a Data.
  def test_made_wrongly
    KINDS.each do |kind, data, names, numbers|
      by_name = names.zip(numbers).to_h
      {
        "nothing" => ->(k) { k.new },
        "one too few" => ->(k) { k.new(*numbers[1..]) },
        "one too many" => ->(k) { k.new(*numbers, 7) },
        "a name too few" => ->(k) { k.new(**by_name.except(names.last)) },
        "a name too many" => ->(k) { k.new(**by_name, zoom: 2) },
        "a wrong name" => ->(k) { k.new(**by_name.except(names.first), zoom: 2) },
        "both ways" => ->(k) { k.new(*numbers, **by_name) },
        "both ways, partly" => ->(k) { k.new(*numbers[1..], names.last => 2) },
        "with a wrong name" => ->(k) { k.new(*numbers).with(zoom: 2) },
        "with a number" => ->(k) { k.new(*numbers).with(2) }
      }.each do |what, make|
        expected = assert_raises(ArgumentError) { make.call(data) }
        error = assert_raises(ArgumentError) { make.call(kind) }
        assert_equal expected.message, error.message, "#{kind}: #{what}"
      end
    end
  end

  def test_never_changes
    KINDS.each do |kind, _, names, numbers|
      one = kind.new(*numbers)
      [one, one.dup, one.clone, kind.new(**names.zip(numbers).to_h), one.with(names.first => 9)].each do |each_one|
        assert_predicate each_one, :frozen?
        assert_raises(FrozenError) { each_one.instance_variable_set(:"@#{names.first}", 2) }
      end
      assert_equal one, one.dup
      refute_respond_to one, :"#{names.first}="
    end
  end

  def test_with
    m = A.new(1.0, 0.0, 0.0, 1.0, 3.0, 4.0)
    assert_equal A.new(1.0, 0.0, 0.0, 1.0, 5.0, 4.0), m.with(e: 5.0)
    assert_same m, m.with
    assert_equal B.new(0, 1, 2, 9), B.new(0, 1, 2, 3).with(y1: 9)
  end

  def test_equal_when_the_numbers_are
    KINDS.each do |kind, data, names, numbers|
      one = kind.new(*numbers)
      same = kind.new(*numbers)
      assert one == same && one.eql?(same) && one.hash == same.hash && !one.equal?(same)
      assert_equal 1, { one => 1 }[same]
      assert_equal 1, [one, same].uniq.size
      names.each { |name| refute_equal one, one.with(name => 77) }
      floats = kind.new(*numbers.map(&:to_f))
      assert_equal one, floats
      refute one.eql?(floats), "1 and 1.0 are equal, but not eql?"
      [data.new(*numbers), numbers, nil, Class.new(kind).new(*numbers)].each { |other| refute_equal one, other }
    end
    no_number = A.new(Float::NAN, 0.0, 0.0, 1.0, 0.0, 0.0)
    assert_equal no_number, no_number
  end

  def test_as_a_hash
    m = A.new(1.0, 0.0, 0.0, 2.0, 3.0, 4.0)
    assert_equal({ a: 1.0, b: 0.0, c: 0.0, d: 2.0, e: 3.0, f: 4.0 }, m.to_h)
    assert_equal %i[a b c d e f], m.to_h.keys
    assert_equal({ "a" => 2.0, "b" => 0.0, "c" => 0.0, "d" => 4.0, "e" => 6.0, "f" => 8.0 }, m.to_h { |name, n| [name.to_s, n * 2] })
  end

  def test_patterns
    m = A.new(1.0, 0.0, 0.0, 2.0, 3.0, 4.0)
    case m
    in [a, b, c, d, e, f] then assert_equal [1.0, 0.0, 0.0, 2.0, 3.0, 4.0], [a, b, c, d, e, f]
    end
    case m
    in { e:, f: } then assert_equal [3.0, 4.0], [e, f]
    end
    assert((m in A[a: 1.0]))
    assert((B.new(1, 2, 3, 4) in B[1, 2, 3, 4]))
    refute((m in { zoom: _ }))
    refute((m in [_, _]))
    assert_equal({ a: 1.0 }, m.deconstruct_keys([:a]))
    assert_equal m.to_h, m.deconstruct_keys(nil)
    assert_raises(TypeError) { m.deconstruct_keys(:a) }
    refute_respond_to m, :to_a
    refute_respond_to m, :to_ary
  end

  def test_shows_itself_as_a_data_does
    box = B.new(-10.0, 1, 2.5, -0.0)
    assert_equal "#<data Asobi::Box x0=-10.0, y0=1, x1=2.5, y1=-0.0>", box.inspect
    assert_equal box.inspect, box.to_s
    assert_equal "#{box.inspect}\n", PP.pp(box, +"")
    assert_equal "#<data Asobi::Affine a=1.0, b=0.0, c=0.0, d=1.0, e=0.0, f=0.0>", ID.inspect
    assert_equal <<~SHOWN, PP.pp(A.new(1 / 3.0, 2 / 3.0, 1 / 3.0, 2 / 3.0, 0.0, 1), +"")
      #<data Asobi::Affine
       a=0.3333333333333333,
       b=0.6666666666666666,
       c=0.3333333333333333,
       d=0.6666666666666666,
       e=0.0,
       f=1>
    SHOWN
  end

  def test_identity
    assert_predicate ID, :identity?
    assert_predicate A.new(1, 0, 0, 1, 0, 0), :identity?
    assert_predicate A.new(1.0, -0.0, 0.0, 1.0, -0.0, 0.0), :identity?
    assert_predicate A.rotate(30) * A.rotate(-30), :identity?
    %i[a b c d e f].each { |name| refute_predicate ID.with(name => 0.5), :identity? }
  end

  MATRICES = [ID, A.rotate(30), A.rotate(90), A.rotate(180), A.scale(-2, 0.5), A.scale(0),
              A.translate(3, -4) * A.rotate(200) * A.scale(3, 1)].freeze

  def test_box_of_a_rectangle_is_around_its_corners
    MATRICES.each do |m|
      corners = [[-15.0, -2.0], [15.0, -2.0], [15.0, 2.0], [-15.0, 2.0]].map { m.apply(*_1) }
      assert_equal B.around(corners), B.of_rect(30, 4, m)
      assert_equal B.of_rect(30, 4, m), rect(30, 4).box(m)
    end
    assert_equal [-15.0, -2.0, 30.0, 4.0], B.of_rect(30, 4, ID).to_a
  end

  # The box of a curve touches the curve on all four sides: compared with
  # many points along it.
  def test_box_of_a_curve
    random = Random.new(3)
    curves = [
      [0, 0, 10, 30, 20, 30, 30, 0], [0, 0, 0, 30, 30, 0, 30, 30], [0, 0, 10, 10, 20, 20, 30, 30], [0, 0, 30, 0, 0, 0, 30, 0],
      [5, 5, 5, 5, 5, 5, 5, 5], [0, 0, 60, 10, -30, 20, 30, 30], [0, 0, 0, 0, 30, 30, 30, 30], [3, 9, 3, -9, 3, 20, 3, 1],
      *Array.new(200) { Array.new(8) { random.rand(-40..40) } }
    ]
    curves.each do |x0, y0, x1, y1, x2, y2, x3, y3|
      curve = Asobi::Path.build { |pen| pen.move(x0, y0).curve(x1, y1, x2, y2, x3, y3) }
      MATRICES.each do |m|
        points = [[x0, y0], [x1, y1], [x2, y2], [x3, y3]].map { m.apply(*_1) }
        along = (0..200).map do |i|
          t = i / 200.0
          weights = [(1 - t)**3, 3 * (1 - t)**2 * t, 3 * (1 - t) * t**2, t**3]
          [0, 1].map { |axis| points.zip(weights).sum { |point, w| point[axis] * w } }
        end
        near = B.around(along)
        box = curve.box(m)
        %i[x0 y0 x1 y1].each { |side| assert_in_delta near.public_send(side), box.public_send(side), 0.05 }
        assert near.x0 >= box.x0 - 1e-9 && near.y0 >= box.y0 - 1e-9 && near.x1 <= box.x1 + 1e-9 && near.y1 <= box.y1 + 1e-9
      end
    end
  end

  def test_box_of_a_path
    assert_nil Asobi::Path.new(commands: []).box(ID)
    mixed = Asobi::Path.build { |pen| pen.move(-5, 0).line(10, 3).close.move(0, -20).curve(0, -20, 40, 0, 0, 20) }
    assert_in_delta(-20, mixed.box(ID).y0)
    assert_in_delta 20, mixed.box(ID).y1
    assert_in_delta(-5, mixed.box(ID).x0)
    assert_in_delta 160 / 9.0, mixed.box(ID).x1
    starts_with_a_curve = Asobi::Path.new(commands: [[:cubic, 5, 5, 6, 6, 9, 9]])
    assert_equal B.new(0.0, 0.0, 9.0, 9.0), starts_with_a_curve.box(ID), "from the origin when nothing moved the pen"
  end

  # A line stretched one way is as wide as it is drawn: the pen is an
  # ellipse then. Compared with many points around it.
  def test_the_box_of_a_line_stretched_one_way
    assert_equal [-60.0, -15.0, 120.0, 30.0], circle(10).outlined(:red, width: 10).scale(width: 4).bounds.to_a.map { _1.round(9) }
    assert_equal [-20.0, 20.0], line(20).rotate(90).outlined(:red, width: 10).scale(width: 4).box(ID).then { |b| [b.x0, b.x1] }.map { _1.round(9) }
    random = Random.new(5)
    100.times do
      m = A.new(*Array.new(6) { random.rand(-3.0..3.0) })
      width = random.rand(0.5..8.0)
      points = (0...720).map do |i| # the far side of the line around a circle, and its pen's own shape around the end of a line
        x, y = Math.cos(i * Math::PI / 360), Math.sin(i * Math::PI / 360)
        [m.apply(x * (6 + width / 2), y * (6 + width / 2)), m.apply(x * width / 2 + 7, y * width / 2)]
      end.transpose
      boxes = [circle(6).outlined(:red, width:), Asobi::Path.new(commands: [[:move, 7, 0], [:line, 7, 0]]).outlined(:red, width:)].map { _1.box(m) }
      points.zip(boxes) do |around, box|
        near = B.around(around)
        %i[x0 y0 x1 y1].each { |side| assert_in_delta near.public_send(side), box.public_send(side), 0.01 * [m.a, m.b, m.c, m.d].map(&:abs).max * 8 }
      end
    end
  end

  # What such a line needs, the view has: nothing of it is cut off.
  def test_the_view_holds_a_line_stretched_one_way
    [circle(10).outlined(:red, width: 10).scale(width: 4), line(20).rotate(90).outlined(:red, width: 10).scale(width: 4),
     circle(10).outlined(:red, width: 10).repeat(2).in_row.scale(width: 4)].each do |picture|
      x, y, width, height = picture.to_svg[/viewBox="([^"]+)"/, 1].split.map(&:to_f)
      box = picture.box(ID)
      assert x <= box.x0 && y <= box.y0 && x + width >= box.x1 && y + height >= box.y1, picture.inspect
    end
  end
end
