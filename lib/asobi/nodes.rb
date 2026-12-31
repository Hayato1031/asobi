# frozen_string_literal: true

module Asobi
  # The picture values themselves. Each is an immutable Data value centred
  # on the origin, and answers:
  #
  #   box(m)  the bounding Box once transformed by Affine m (nil if empty)
  #
  # They say what a picture is and how big it is, nothing about how it is
  # drawn: Asobi::Drawing (drawing.rb) turns them into drawing instructions,
  # and a renderer such as Asobi::SVG follows those.
  #
  # Data's own +with+ is removed: asobi has no word "with" (DESIGN §5).
  module Picture
    def self.define(*fields, &)
      Data.define(*fields) do
        include Art
        include Node
        undef_method :with
        class_eval(&)
      end
    end
  end

  Circle = Picture.define(:r) do
    def box(m) = Asobi::Ellipse.box_of(r, r, m)
  end

  Ellipse = Picture.define(:rx, :ry) do
    # Exact box of a transformed ellipse.
    def self.box_of(rx, ry, m)
      hx = Math.hypot(m.a * rx, m.c * ry)
      hy = Math.hypot(m.b * rx, m.d * ry)
      Asobi::Box.new(m.e - hx, m.f - hy, m.e + hx, m.f + hy)
    end

    def box(m) = Asobi::Ellipse.box_of(rx, ry, m)
  end

  Rect = Picture.define(:w, :h) do
    def box(m) = Asobi::Box.of_rect(w, h, m)
  end

  # Words, centred on the origin. The box is an estimate: about 0.6 of the
  # size per Latin letter, a full size per wide (e.g. Japanese) character.
  # Only the browser knows the real width, so the words may end a little
  # inside or outside their box. So the box also says how far they may
  # reach at most, in nearly any font (Box#words): an effect cuts off what
  # it does not expect.
  #
  # +align+ says where the words sit in their box. :center (the usual) puts
  # them in its middle both ways. A side (:left, :right, :top, :bottom) or
  # a corner (:top_left ...) puts the words' own edge exactly on that side
  # of the box, whatever the font, and leaves only the far side an
  # estimate: the start of the first letter or the end of the last, the
  # font's top line, or the baseline the letters stand on (see
  # Asobi::Drawing, "Text"). Rows, columns and tables use it to line words
  # up by an edge (see Text.flush); the box itself is the same either way.
  #
  # +weight+ (1 to 1000) and +spacing+ (between the letters) are nil unless
  # they were given (the word text). The spacing is in the box. So is that
  # words have a weight, but not which: nothing moves as it follows a value.
  Text = Picture.define(:string, :size, :font, :align, :weight, :spacing) do
    def initialize(string:, size: 16.0, font: nil, align: :center, weight: nil, spacing: nil)
      unless Asobi::Text::ALIGNS.include?(align)
        raise ArgumentError, "a Text's align is one of #{Asobi::Text::ALIGNS.map(&:inspect).join(", ")} (got #{align.inspect})"
      end

      string = Asobi::Text.utf8(string).dup.freeze
      size = size.to_f
      # (n * 0.6 is what sum answers for n of them, to the last bit)
      wide = string.ascii_only? ? string.length * 0.6 : string.each_char.sum { |ch| ch.ascii_only? ? 0.6 : 1.0 }
      wide += Asobi::Text.bolder(string) if weight
      @estimated_width = wide * size
      if spacing && !string.empty?
        spacing = spacing.to_f
        letters = string.grapheme_clusters.size
        @estimated_width = Asobi::Text.spaced(@estimated_width, letters, spacing)
      end
      @reach = Asobi::Text.reach(string, size, align, @estimated_width, weight, letters, spacing)
      super(string:, size:, font: font && Asobi::Text.utf8(font).dup.freeze, align:, weight:, spacing: spacing&.to_f)
    end

    attr_reader :estimated_width

    def box(m)
      return nil if string.empty?

      Asobi::Box.of_rect(estimated_width, size * 1.2, m, reached(m))
    end

    # The box of the band that the small letters of the words fill, whatever
    # the font: narrower and much lower than the box.
    def band(m) = Asobi::Box.of_rect(estimated_width * 0.8, size * 0.5, m)

    # The side the words keep to across (:left, :right or nil) and along
    # (:top, :bottom or nil).
    def across = align.end_with?("left") ? :left : (align.end_with?("right") ? :right : nil)
    def along = align.start_with?("top") ? :top : (align.start_with?("bottom") ? :bottom : nil)

    # The same words, flush with side +x+ (:left, :center, :right) and +y+
    # (:top, :center, :bottom) of their box; nil keeps that direction as
    # it is. The answer is this very Text when nothing changes.
    def flush_to(x: nil, y: nil)
      h = x.nil? ? across : (x == :center ? nil : x)
      v = y.nil? ? along : (y == :center ? nil : y)
      name = [v, h].compact.join("_")
      name = name.empty? ? :center : name.to_sym
      name == align ? self : Asobi::Text.new(string:, size:, font:, align: name, weight:, spacing:)
    end

    # +art+ with the words it is made of flush with side +x+ and +y+ (as
    # for flush_to), when they decide its edges: a Text, a Text in colours
    # or effects, or a Text moved or resized (not turned or mirrored, so
    # its sides stay its sides). Anything else answers as it is: a group's
    # edges are those of its pictures' boxes, and a group keeps its own
    # arrangement. Arranging words (in_row, in_column, beside, above and
    # the tables of to_art) asks for the side they line pictures up by, or
    # :center, so arranging again starts from scratch.
    def self.flush(art, x: nil, y: nil)
      case art
      when Asobi::Text then art.flush_to(x:, y:)
      when Asobi::Styled
        inner = flush(art.art, x:, y:)
        inner.equal?(art.art) ? art : Asobi::Styled.new(inner, art.style)
      when Asobi::Transformed
        m = art.matrix
        return art unless m.b.zero? && m.c.zero? && m.a.positive? && m.d.positive?

        inner = flush(art.art, x:, y:)
        inner.equal?(art.art) ? art : Asobi::Transformed.new(inner, m)
      else art
      end
    end
  end

  class Text
    ALIGNS = %i[center left right top bottom top_left top_right bottom_left bottom_right].freeze
    WEIGHTS = { normal: 400, bold: 700 }.freeze # as CSS has them

    # How far letters may reach (Text#reach), for a size of 1. Measured in
    # Chrome in some 50 fonts: a W is up to 1.0 wide, a little more in a few
    # (what is painted on has some room to spare: SVG's region), an emoji
    # 1.0 to 1.25. In the middle of the box, letters stand up to 0.2 out
    # above and below; flush with its top or bottom, tails hang up to 0.3
    # out below. An f or a j leans out a little before its own start or end.
    # Only a font of flourishes (Zapfino) goes further. The bold letters of
    # some 240 fonts: a W is up to 1.25 wide.
    WIDEST = 1.0
    WIDEST_BOLD = 1.25 # over a weight of 500
    WIDEST_OTHER = 1.3 # not ASCII
    ABOVE = 0.2
    BELOW = 0.3
    LEAN = 0.1

    # +given+ as an SVG and a reel have their words: in UTF-8. Words in another
    # encoding are written in it, and where Ruby was not told what the bytes
    # are (File.binread, no locale) they are UTF-8 already.
    def self.utf8(given)
      string = given.to_s
      return string if string.encoding == Encoding::UTF_8 || string.ascii_only?

      from = [Encoding::BINARY, Encoding::US_ASCII].include?(string.encoding) ? Encoding::UTF_8 : string.encoding
      words = string.dup.force_encoding(from).encode(Encoding::UTF_8)
      raise EncodingError unless words.valid_encoding?

      words
    rescue EncodingError
      raise Messages.error(ArgumentError, :text_unreadable, encoding: from)
    end

    # Where the letters may be when their box is +width+ wide, as the middle
    # of that and half of its size (x, y, w, h): half of what they may be
    # wider goes to each side, or all of it to the far one when they keep to
    # a side. Worked out once for a Text: a page of letters that move asks
    # for thousands of boxes a frame. (+letters+: how many +spacing+ is between)
    def self.reach(string, size, align, width, weight = nil, letters = nil, spacing = nil)
      ascii = string.ascii_only? ? string.length : string.each_char.count(&:ascii_only?)
      most = (ascii * (weight && weight > 500 ? WIDEST_BOLD : WIDEST) + (string.length - ascii) * WIDEST_OTHER) * size
      back = 0.0
      if letters
        most = spaced(most, letters, spacing)
        # Letters put back by more than they are wide go the other way, narrow
        # ones the furthest, and an SVG does not centre them any more.
        most = [most, back = letters * -spacing].max if spacing.negative?
      end
      up = down = size * (0.6 + ABOVE)
      left = right = [most / 2, back].max
      unless align == :center
        if align.end_with?("left")
          left = width / 2 + size * LEAN + back
          right = most - width / 2
        elsif align.end_with?("right")
          left = most - width / 2
          right = width / 2 + size * LEAN + back
        end
        down = size * (0.6 + BELOW) if align.start_with?("top", "bottom")
      end
      [(right - left) / 2, (down - up) / 2, (left + right) / 2, (up + down) / 2].freeze
    end

    # How much wider than 0.6 each the letters of +string+ are taken to be when
    # they have a weight. In bold fonts capitals take 0.7 to 0.87 of the size,
    # and a word in capitals ("RUBY") was cut at the edge of the window.
    def self.bolder(string)
      (string.count("A-LN-VX-Z") * 0.18) + (string.count("MW@%") * 0.4) + (string.count("mw") * 0.3) + (string.count("0-9") * 0.1)
    end

    # How wide +letters+ letters are that take +width+ side by side, with
    # +spacing+ between them: from the first to the last, whichever way that
    # is, and the half of each that is beyond its middle.
    def self.spaced(width, letters, spacing)
      one = width / letters
      (width - one + (letters - 1) * spacing).abs + one
    end

    private

    # The box around that, under +m+ (Box.of_rect in short).
    def reached(m)
      x, y, w, h = @reach
      middle_x = m.a * x + m.c * y + m.e
      middle_y = m.b * x + m.d * y + m.f
      wide = (m.a * w).abs + (m.c * h).abs
      high = (m.b * w).abs + (m.d * h).abs
      Box.new(middle_x - wide, middle_y - high, middle_x + wide, middle_y + high)
    end
  end

  # Invisible, but takes up room. Useful as a gap in a row.
  Space = Picture.define(:w, :h) do
    def box(m) = Asobi::Box.of_rect(w, h, m)
  end

  # A photo or a logo from a file (an ImageFile), +w+ by +h+ whatever its
  # own shape. Like any shape it is painted in the colour around it, where
  # you can see something of it; in its own colours, as the word image
  # makes it, it has a style that says so (see Style::OWN).
  Image = Picture.define(:file, :w, :h) do
    def box(m) = Asobi::Box.of_rect(w, h, m)

    # The file by its name only: its folder is nobody else's business.
    def inspect = "#<Asobi::Image #{file.name} #{Asobi.fmt(w)}x#{Asobi.fmt(h)}>"
    alias_method :to_s, :inspect
    def pretty_print(q) = q.text(inspect)
  end

  # Any outline made of straight and curved pieces, possibly several of them
  # (a ring is two circles with fill_rule: :evenodd, so the hole is clear).
  #
  # +commands+ is a list of
  #   [:move, x, y]                          start a new piece here
  #   [:line, x, y]                          straight to (x, y)
  #   [:cubic, x1, y1, x2, y2, x, y]         cubic Bézier to (x, y)
  #   [:close]                               straight back to the piece's start
  #
  # Build one with Path.new(commands: [...], fill_rule: :nonzero), or with
  # the helpers Path.build { |pen| ... }, Path.polyline and Path.smooth.
  # A Path is filled (black) unless styled; open lines are given
  # outlined(:black) by the shape words.
  Path = Picture.define(:commands, :fill_rule) do
    alias_method :keep, :initialize # Data's own, which keeps what it is given

    def initialize(commands:, fill_rule: :nonzero)
      clean = commands.map { |command| Asobi::Path.clean?(command) ? command : Asobi::Path.clean(command) }
      unless %i[nonzero evenodd].include?(fill_rule.to_sym)
        raise ArgumentError, "fill_rule is :nonzero or :evenodd (got #{fill_rule.inspect})"
      end

      keep(commands: clean.freeze, fill_rule: fill_rule.to_sym)
    end

    # A command as a Path keeps it: a Symbol and Floats, frozen.
    def self.clean(command)
      name, *numbers = command
      name = name.to_sym
      unless Asobi::Path::ARITY[name] == numbers.size && numbers.all?(Numeric)
        raise ArgumentError, "Path command #{command.inspect} is not one of " \
                             "[:move, x, y], [:line, x, y], [:cubic, x1, y1, x2, y2, x, y], [:close]"
      end

      [name, *numbers.map(&:to_f)].freeze
    end

    # Is it one already? (Those of the shape words are.)
    def self.clean?(command)
      return false unless command.instance_of?(Array) && command.frozen?

      name, x1, y1, x2, y2, x, y = command
      case name
      when :move, :line then command.size == 3 && x1.is_a?(Float) && y1.is_a?(Float)
      when :cubic
        command.size == 7 && x1.is_a?(Float) && y1.is_a?(Float) && x2.is_a?(Float) && y2.is_a?(Float) &&
          x.is_a?(Float) && y.is_a?(Float)
      else name == :close && command.size == 1
      end
    end

    # Straight lines through [x, y] points.
    def self.polyline(points, closed: false, fill_rule: :nonzero)
      new(commands: lines(points, closed), fill_rule:)
    end

    # A smooth curve through every point (Catmull-Rom, drawn as cubic
    # Béziers). Closed curves wrap around smoothly too.
    def self.smooth(points, closed: false, fill_rule: :nonzero)
      new(commands: curves(points, closed), fill_rule:)
    end

    # polyline, or smooth, for points that are known to be two Floats each:
    # nothing is left to check.
    def self.through(points, closed: false, smooth: false)
      allocate.__send__(:through, (smooth ? curves(points, closed) : lines(points, closed)).freeze)
    end

    def through(commands)
      keep(commands:, fill_rule: :nonzero)
      self
    end
    private :through

    # The commands of polyline ...
    def self.lines(points, closed)
      first, *rest = points
      commands = [[:move, *first].freeze, *rest.map { [:line, *_1].freeze }]
      commands << Asobi::Path::CLOSE if closed
      commands
    end

    # ... and of smooth. Each piece goes from p1 to p2, and the points before
    # and after say in which direction it leaves and arrives.
    def self.curves(points, closed)
      return lines(points, closed) if points.size < 3

      n = points.size
      at = closed ? ->(i) { points[i % n] } : ->(i) { points[i.clamp(0, n - 1)] }
      commands = [[:move, *points[0]].freeze]
      p0, p1, p2 = at.(-1), at.(0), at.(1)
      (closed ? n : n - 1).times do |i|
        p3 = at.(i + 2)
        commands << [:cubic, p1[0] + (p2[0] - p0[0]) / 6.0, p1[1] + (p2[1] - p0[1]) / 6.0,
                     p2[0] - (p3[0] - p1[0]) / 6.0, p2[1] - (p3[1] - p1[1]) / 6.0, *p2].freeze
        p0 = p1
        p1 = p2
        p2 = p3
      end
      commands << Asobi::Path::CLOSE if closed
      commands
    end

    #   Path.build(fill_rule: :evenodd) do |pen|
    #     pen.move(0, -10).curve(5, -10, 10, -5, 10, 0).line(0, 10).close
    #   end
    def self.build(fill_rule: :nonzero)
      pen = Asobi::Path::Pen.new
      yield pen
      new(commands: pen.commands, fill_rule:)
    end

    def closed? = commands.any? { _1.first == :close }

    # Exact box, curves included: an affine image of a Bézier is the Bézier
    # of the transformed control points.
    def box(m)
      return nil if commands.empty?

      a, b, c, d, e, f = m.a, m.b, m.c, m.d, m.e, m.f
      xs = []
      ys = []
      from_x = from_y = 0.0
      commands.each do |name, x1, y1, x2, y2, x, y|
        case name
        when :move, :line
          xs << (from_x = a * x1 + c * y1 + e)
          ys << (from_y = b * x1 + d * y1 + f)
        when :cubic
          to_x = a * x + c * y + e
          to_y = b * x + d * y + f
          Asobi::Geometry.cubic_reach(xs, from_x, a * x1 + c * y1 + e, a * x2 + c * y2 + e, to_x)
          Asobi::Geometry.cubic_reach(ys, from_y, b * x1 + d * y1 + f, b * x2 + d * y2 + f, to_y)
          from_x = to_x
          from_y = to_y
        end
      end
      Asobi::Box.new(xs.min, ys.min, xs.max, ys.max)
    end
  end

  class Path
    ARITY = { move: 2, line: 2, cubic: 6, close: 0 }.freeze
    CLOSE = [:close].freeze

    # Collects path commands for Path.build.
    class Pen
      attr_reader :commands

      def initialize = @commands = []
      def move(x, y) = add(:move, x, y)
      def line(x, y) = add(:line, x, y)
      def curve(x1, y1, x2, y2, x, y) = add(:cubic, x1, y1, x2, y2, x, y)
      def close = add(:close)

      private

      def add(*command)
        @commands << command.freeze
        self
      end
    end
  end

  [Circle, Ellipse, Rect, Text, Space, Image, Path].each { _1.include(Bare) }

  # A picture with colours, lines or opacity. Built by Asobi.restyle.
  Styled = Picture.define(:art, :style) do
    alias_method :keep, :initialize # Data's own, which keeps what it is given

    def initialize(art:, style:)
      keep(art:, style: Asobi::Style.clean(style))
    end

    # Styled.new for a style that is clean and frozen already (that of
    # another picture, or one just written down): three times as fast.
    def self.made(art, style) = allocate.__send__(:made, art, style)

    def made(art, style)
      keep(art:, style:)
      self
    end
    private :made

    # (a Hash is equal in any order, but which effect comes first shows)
    def ==(other) = super && Asobi::Effects.same_order?(style[:effects], other.style[:effects])
    def eql?(other) = super && Asobi::Effects.same_order?(style[:effects], other.style[:effects])

    def box(m)
      inner = Asobi::Style.stroked?(style) ? Asobi::Style.around([art], style, m) : art.box(m)
      Asobi::Effects.grow(inner, style[:effects], m)
    end
  end

  # A picture moved, turned or resized. Built by Asobi.transform.
  Transformed = Picture.define(:art, :matrix) do
    def box(m) = art.box(m * matrix)
  end

  Messages.add(:text_unreadable,
               en: "asobi can't read these words: they are no good %{encoding}. When they come from a file, say what it is " \
                   "written in, like text(File.read(\"words.txt\", encoding: \"Shift_JIS:UTF-8\"))",
               ja: "この文字を読めません（%{encoding} として正しくありません）。ファイルから読んだ文字なら、何で書かれているかを" \
                   "伝えてください。例：text(File.read(\"words.txt\", encoding: \"Shift_JIS:UTF-8\"))")
end
