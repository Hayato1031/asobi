# frozen_string_literal: true

module Asobi
  # A few numbers under names that never change: what Data.define(:a, :b)
  # makes. But a Data makes a Hash on the way to every new object, and a
  # moving picture makes thousands of matrices and boxes a second. So Affine
  # and Box are written out by hand: they do all that a Data does, in the
  # same words, and are made twice as fast.
  #
  # A class that includes this has AS_DATA, a Data with the same names, and
  # +numbers+, its numbers in that order.
  module Numbers
    NONE = Object.new.freeze # where no number was given

    def self.included(numbers) = numbers.extend(ClassMethods)

    module ClassMethods
      def members = self::AS_DATA.members
      def [](...) = new(...)
    end

    def members = self.class.members
    def to_h(&) = members.zip(numbers).to_h.to_h(&)
    def deconstruct = numbers
    def deconstruct_keys(names) = self.class::AS_DATA.new(*numbers).deconstruct_keys(names)
    def with(**changes) = changes.empty? ? self : self.class.new(**to_h, **changes)

    def ==(other) = other.instance_of?(self.class) && numbers == other.numbers
    def eql?(other) = other.instance_of?(self.class) && numbers.eql?(other.numbers)
    def hash = [self.class, *numbers].hash

    def inspect = "#<data #{self.class} #{to_h.map { |name, n| "#{name}=#{n.inspect}" }.join(", ")}>"
    alias to_s inspect

    # What pp and irb show, over several lines when it is long.
    def pretty_print(q)
      q.group(1, "#<data #{self.class}", ">") do
        q.seplist(to_h, -> { q.text "," }) do |name, n|
          q.breakable
          q.text "#{name}="
          q.group(1) do
            q.breakable ""
            q.pp n
          end
        end
      end
    end

    private

    def initialize_copy(_) = freeze

    # The numbers when they were given by name, or are too few: a real Data
    # reads them, or says what is wrong with them.
    def read(given, named) = self.class::AS_DATA.new(*given.reject { NONE.equal?(_1) }, **named).to_h.values
  end

  # 2D affine transform:  x' = a*x + c*y + e,  y' = b*x + d*y + f
  #
  # Coordinates are the screen's: x to the right, y downwards. With y pointing down
  # the usual rotation matrix turns things clockwise, which is what
  # rotate(45) promises.
  class Affine
    include Numbers

    AS_DATA = Data.define(:a, :b, :c, :d, :e, :f)
    attr_reader(*AS_DATA.members)

    def initialize(a = NONE, b = NONE, c = NONE, d = NONE, e = NONE, f = NONE, **named)
      a, b, c, d, e, f = read([a, b, c, d, e, f], named) if NONE.equal?(f) || !named.empty?
      @a = a
      @b = b
      @c = c
      @d = d
      @e = e
      @f = f
      freeze
    end

    def self.translate(x, y) = new(1.0, 0.0, 0.0, 1.0, x.to_f, y.to_f)
    def self.scale(sx, sy = sx) = new(sx.to_f, 0.0, 0.0, sy.to_f, 0.0, 0.0)

    # Clockwise, in degrees. Quarter turns are exact, so rotate(90) four
    # times gives back exactly the same picture.
    def self.rotate(degrees)
      radians = degrees * Math::PI / 180
      cos = Math.cos(radians)
      sin = Math.sin(radians)
      cos = 0.0 if cos.abs < 1e-12
      sin = 0.0 if sin.abs < 1e-12
      new(cos, sin, -sin, cos, 0.0, 0.0)
    end

    def self.tidy(value) = value.abs < 1e-12 ? 0.0 : value

    # Composition: (self * other) applies +other+ first, then +self+.
    def *(other)
      Affine.new(
        @a * other.a + @c * other.b,
        @b * other.a + @d * other.b,
        @a * other.c + @c * other.d,
        @b * other.c + @d * other.d,
        @a * other.e + @c * other.f + @e,
        @b * other.e + @d * other.f + @f
      )
    end

    def apply(x, y) = [@a * x + @c * y + @e, @b * x + @d * y + @f]

    # Only the turning and stretching part (no moving): for directions.
    def linear = Affine.new(a, b, c, d, 0.0, 0.0)

    # Does it press everything onto a line or a point, or nearly?
    def flat? = (@a * @d - @b * @c).abs < 1e-12

    # The linear part undone (the identity when it can't be undone).
    def inverse_linear
      return IDENTITY if flat?

      det = a * d - b * c
      Affine.new(d / det, -b / det, -c / det, a / det, 0.0, 0.0)
    end

    # How much this transform stretches lengths, on average (for strokes).
    def stretch = Math.sqrt((a * d - b * c).abs)

    # Does it stretch every way alike (moved, turned, sized and mirrored,
    # but not wider than it is taller)?
    def even? = Affine.even?(@a, @b, @c, @d)

    def self.even?(a, b, c, d)
      least = 1e-9 * (a.abs + b.abs + c.abs + d.abs)
      ((a - d).abs <= least && (b + c).abs <= least) || ((a + d).abs <= least && (b - c).abs <= least)
    end

    # How far a circle of radius 1 reaches under it, sideways and up and
    # down: what a line with round ends, or a blur, takes around a picture.
    def reaches
      return [Math.hypot(@a, @c), Math.hypot(@b, @d)] unless even?

      k = stretch
      [k, k]
    end

    def identity? = @a == 1.0 && @b == 0.0 && @c == 0.0 && @d == 1.0 && @e == 0.0 && @f == 0.0
    def translation? = a == 1.0 && b.zero? && c.zero? && d == 1.0

    protected

    def numbers = [@a, @b, @c, @d, @e, @f]
  end

  IDENTITY = Affine.new(1.0, 0.0, 0.0, 1.0, 0.0, 0.0)

  # Axis-aligned bounding box, in picture coordinates (y down).
  #
  # The box of a picture with words in it also knows +words+: the Box its
  # letters may reach, at most (see Asobi::Text), which nothing but what an
  # effect may paint on goes by (whole; see Asobi::Drawing.effect). It is a
  # note beside the four numbers and no part of them: pictures are lined up
  # and shown by the numbers alone, and boxes with the same ones are equal.
  # Whatever makes a box from another takes the note along (union, grow,
  # moved, alike), so it comes through groups and motions with the box.
  class Box
    include Numbers

    AS_DATA = Data.define(:x0, :y0, :x1, :y1)
    attr_reader(*AS_DATA.members)
    attr_reader :words # nil without words

    def initialize(x0 = NONE, y0 = NONE, x1 = NONE, y1 = NONE, **named)
      x0, y0, x1, y1 = read([x0, y0, x1, y1], named) if NONE.equal?(y1) || !named.empty?
      @x0 = x0
      @y0 = y0
      @x1 = x1
      @y1 = y1
      freeze
    end

    def self.around(points)
      xs = points.map(&:first)
      ys = points.map(&:last)
      new(xs.min.to_f, ys.min.to_f, xs.max.to_f, ys.max.to_f)
    end

    # The box around a rectangle w x h centred on the origin, transformed:
    # around its four corners (-x, -y), (x, -y), (x, y) and (-x, y).
    # +words+: as for with_words.
    def self.of_rect(w, h, m, words = nil)
      x = w / 2.0
      y = h / 2.0
      right_x = m.a * x
      right_y = m.b * x
      down_x = m.c * y
      down_y = m.d * y
      e = m.e
      f = m.f
      xs = [-right_x - down_x + e, right_x - down_x + e, right_x + down_x + e, down_x - right_x + e]
      ys = [-right_y - down_y + f, right_y - down_y + f, right_y + down_y + f, down_y - right_y + f]
      return new(xs.min.to_f, ys.min.to_f, xs.max.to_f, ys.max.to_f) unless words

      noted(xs.min.to_f, ys.min.to_f, xs.max.to_f, ys.max.to_f, words)
    end

    # Box.new with its words (with_words).
    def self.noted(x0, y0, x1, y1, words) = allocate.__send__(:noted, x0, y0, x1, y1, words)

    def self.union(boxes)
      boxes = boxes.compact
      return nil if boxes.empty?

      box = new(boxes.map(&:x0).min, boxes.map(&:y0).min, boxes.map(&:x1).max, boxes.map(&:y1).max)
      words = boxes.filter_map(&:words)
      words.empty? ? box : box.with_words(union(words))
    end

    def width = x1 - x0
    def height = y1 - y0
    def cx = (x0 + x1) / 2.0
    def cy = (y0 + y1) / 2.0

    def grow(n)
      return Box.new(x0 - n, y0 - n, x1 + n, y1 + n) unless @words

      Box.noted(x0 - n, y0 - n, x1 + n, y1 + n, @words.grow(n))
    end

    # Grown by what is +n+ around the picture (half a line, a blur) before
    # it is put under +m+, which may stretch it one way more.
    def grow_under(m, n)
      x, y = m.reaches
      return grow(n * x) if x == y

      alike { Box.new(_1.x0 - n * x, _1.y0 - n * y, _1.x1 + n * x, _1.y1 + n * y) }
    end

    def moved(dx, dy) = alike { Box.new(_1.x0 + dx, _1.y0 + dy, _1.x1 + dx, _1.y1 + dy) }

    # This box with the note that its letters may reach +words+ (a Box; nil:
    # it has none).
    def with_words(words) = words ? Box.noted(x0, y0, x1, y1, words) : self

    # The box the block makes of this one, and of its words in the same way.
    def alike
      made = yield self
      words && made ? made.with_words(yield(words)) : made
    end

    # The box with all that its letters may reach.
    def whole
      return self unless words

      Box.new([x0, words.x0].min, [y0, words.y0].min, [x1, words.x1].max, [y1, words.y1].max)
    end

    # Strictly overlapping (touching edges do not count).
    def overlap?(other) = x0 < other.x1 && other.x0 < x1 && y0 < other.y1 && other.y0 < y1

    # [x, y, width, height]: its top-left corner and its size.
    def to_a = [x0, y0, width, height]

    protected

    def numbers = [@x0, @y0, @x1, @y1]

    private

    def noted(x0, y0, x1, y1, words)
      @words = words
      initialize(x0, y0, x1, y1)
      self
    end
  end

  module Geometry
    module_function

    # Adds to +list+ how far a cubic Bézier reaches along one axis: its end
    # points and any turning points in between. p0..p3 are numbers (one
    # coordinate).
    def cubic_reach(list, p0, p1, p2, p3)
      list << p0 << p3
      # Most pieces of a curve go one way all along (each point clearly
      # further than the last), and never turn.
      return if p1 - p0 > 1e-9 && p2 - p1 > 1e-9 && p3 - p2 > 1e-9
      return if p0 - p1 > 1e-9 && p1 - p2 > 1e-9 && p2 - p3 > 1e-9

      # Derivative / 3 is a quadratic  qa t^2 + qb t + qc
      qa = -p0 + 3.0 * p1 - 3.0 * p2 + p3
      qb = 2.0 * (p0 - 2.0 * p1 + p2)
      qc = p1 - p0
      if qa.abs < 1e-12
        cubic_turn(list, -qc / qb, p0, p1, p2, p3) unless qb.abs < 1e-12
      else
        disc = qb * qb - 4.0 * qa * qc
        return if disc < 0.0

        root = Math.sqrt(disc)
        cubic_turn(list, (-qb + root) / (2.0 * qa), p0, p1, p2, p3)
        cubic_turn(list, (-qb - root) / (2.0 * qa), p0, p1, p2, p3)
      end
    end

    # Where the curve is at +t+, when that lies between its ends.
    def cubic_turn(list, t, p0, p1, p2, p3)
      return unless t > 0.0 && t < 1.0

      u = 1.0 - t
      list << u * u * u * p0 + 3.0 * u * u * t * p1 + 3.0 * u * t * t * p2 + t * t * t * p3
    end

    # A point at +distance+ from the origin, +degrees+ clockwise from straight up.
    def polar(distance, degrees)
      radians = degrees * Math::PI / 180
      [Affine.tidy(distance * Math.sin(radians)), Affine.tidy(-distance * Math.cos(radians))]
    end
  end
end
