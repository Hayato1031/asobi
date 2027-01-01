# frozen_string_literal: true

module Asobi
  # Asobi::Art is to pictures what Enumerable is to collections.
  #
  # Enumerable asks you for one method, +each+, and gives you everything
  # else. Asobi::Art asks you for one method, +to_art+, and gives you every
  # word in this module:
  #
  #   class Flower
  #     include Asobi::Art
  #     def to_art = ellipse(width: 12, height: 32).move(up: 22).repeat(8).in_fan
  #   end
  #
  #   Flower.new.rotate(15).colored(:crimson).save("flower.svg")
  #
  # Every word answers a new picture. Nothing is drawn "onto" anything, and
  # no picture is ever changed in place.
  module Art
    # The shape words (circle, rect ...) are available, privately, inside
    # any class that includes Art, even without require "asobi".
    include Shapes
    private(*Shapes::WORDS)

    # Where save sends each kind of file. Later parts of asobi add more
    # (".html" for motion), as  Asobi::Art::SAVERS[".html"] = ->(art, path, **options) { ... }
    SAVERS = {
      ".svg" => ->(art, path, **options) { File.write(path, SVG.document(Asobi.art(art), **Screen.for_svg(options))) }
    }

    # --- combining ---------------------------------------------------------

    # This picture on top of +other+.
    def on(other)
      return Many.made([other, self].freeze) if is_a?(Node) && other.is_a?(Node) # two still pictures

      Asobi.stack(self, other, :on)
    end

    # +other+ on top of this picture.
    def under(other)
      return Many.made([self, other].freeze) if is_a?(Node) && other.is_a?(Node)

      Asobi.stack(self, other, :under)
    end

    # a + b is a.under(b): what you write later lies on top.
    def +(other) = under(other)

    # Copies in the same place, until you arrange them.  a * 12
    def repeat(count = 2, times: count)
      n = Check.whole(times, word: :repeat, name: :times, example: "repeat(12)", max: Check::MOST_PICTURES)
      Asobi.change(self) { |art| Many.made(Array.new(n, art).freeze) }
    end

    def *(count) = repeat(count)

    # Side by side, this one on the left. align: :top or :bottom lines up
    # their tops or bottoms instead of their middles (see Many#in_row).
    def beside(other, gap: 0, align: :center)
      Check.number(gap, word: :beside, name: :gap, example: "a.beside(b, gap: 4)") unless Value.number?(gap)
      side = Anchor.align(align, word: :beside, along: :row, example: "a.beside(b, align: :bottom)")
      Asobi.pair(self, other) { |a, b| Many.made([a, b].freeze).in_row(gap:, align: side) }
    end

    # Stacked, this one on top. align: :left or :right lines up their left
    # or right edges instead of their middles (see Many#in_column).
    def above(other, gap: 0, align: :center)
      Check.number(gap, word: :above, name: :gap, example: "a.above(b, gap: 4)") unless Value.number?(gap)
      side = Anchor.align(align, word: :above, along: :column, example: "a.above(b, align: :left)")
      Asobi.pair(self, other) { |a, b| Many.made([a, b].freeze).in_column(gap:, align: side) }
    end

    # --- changing ----------------------------------------------------------
    # Every change happens around the origin (the centre of a fresh shape),
    # unless you name another point: rotate(around:) and scale(from:) take
    # a point of the picture's own box (:center, :top, :bottom_left ...,
    # see Asobi::Anchor) or [x, y].
    #
    # Where a number goes, a value may go (Asobi::Value), and the picture
    # follows it: star.move(right: by(:mouse_x) * 50). It is asked where a
    # number turns out to be no plain one, so a plain number pays nothing.

    def move(right: 0, left: 0, up: 0, down: 0)
      unless Check.plain?(right) && Check.plain?(left) && Check.plain?(up) && Check.plain?(down)
        return Value.moved(self, right:, left:, up:, down:) if Value.any?(right, left, up, down)

        { right:, left:, up:, down: }.each do |name, v|
          Check.number(v, word: :move, name:, example: "move(right: 10, up: 5)")
        end
      end
      Asobi.change(self) { |art| Asobi.transform(art, Affine.translate(right - left, down - up)) }
    end

    # Clockwise, in degrees.  rotate(45), rotate(90)
    # needle.rotate(30, around: :bottom) turns a needle around its foot.
    def rotate(degrees = 45, around: :origin)
      unless Check.plain?(degrees)
        return Value.part(self, :rotate, degrees, around:) if Value.any?(degrees)

        Check.number(degrees, word: :rotate, name: :degrees, example: "rotate(45)")
      end
      unless around.equal?(:origin)
        return Value.part(self, :rotate, degrees, around:) if Value.any?(around)

        around = Anchor.check(around, word: :rotate, name: :around, example: "rotate(30, around: :bottom)")
      end
      turn = Affine.rotate(degrees)
      Asobi.change(self) { |art| Anchor.around(art, turn, around) }
    end

    # scale(2), or scale(width: 2, height: 1) to stretch one way only.
    # bar.scale(height: 2, from: :bottom) grows upwards, its foot staying put.
    def scale(factor = nil, width: nil, height: nil, from: :origin)
      factor = 2 if factor.nil? && width.nil? && height.nil?
      w = width || factor || 1
      h = height || factor || 1
      unless Check.plain?(w) && Check.plain?(h)
        return Value.part(self, :scale, factor, width:, height:, from:) if Value.any?(w, h)

        Check.number(w, word: :scale, name: :width, example: "scale(width: 2, height: 1)")
        Check.number(h, word: :scale, name: :height, example: "scale(width: 2, height: 1)")
      end
      unless from.equal?(:origin)
        return Value.part(self, :scale, factor, width:, height:, from:) if Value.any?(from)

        from = Anchor.check(from, word: :scale, name: :from, example: "scale(height: 2, from: :bottom)")
      end
      stretch = Affine.scale(w, h)
      Asobi.change(self) { |art| Anchor.around(art, stretch, from) }
    end

    # Left becomes right.
    def mirror = scale(width: -1, height: 1)

    # Top becomes bottom.
    def flip = scale(width: 1, height: -1)

    # --- colouring ---------------------------------------------------------

    # One colour paints the picture. Several colours on a Many go round its
    # pictures in turn; on a single picture the first one is used.
    #
    # With from: or to: (or angle:, around:) it is a gradient instead:
    #
    #   colored(from: :gold, to: :crimson)            top to bottom
    #   colored(from: :gold, to: :crimson, angle: 90) turned 90 degrees clockwise
    #   colored(from: :white, to: :navy, around: true) from the centre outwards
    #   colored(:gold, :crimson, around: true)        the two colours, as from and to
    #
    # A missing from is crimson and a missing to is navy. On a Many the
    # gradient flows once across the whole group. It belongs to the
    # picture: move, turn or resize the picture and the gradient goes along.
    #
    # Colours given to pictures inside a Many are kept: only the ones
    # without a colour of their own take the group's. With all: true the
    # new colour wins all the way in, also over the colours inside:
    #
    #   [star.colored(:gold), circle].to_art.in_row.colored(:navy)             the star stays gold
    #   [star.colored(:gold), circle].to_art.in_row.colored(:navy, all: true)  both are navy
    def colored(*colors, from: nil, to: nil, angle: nil, around: nil, all: false)
      Asobi.all_option(all, word: :colored, example: "row.colored(:navy, all: true)") unless false.equal?(all)
      unless from.nil? && to.nil? && angle.nil? && around.nil?
        if Value.any?(*colors, from, to, angle)
          return Value.part(self, :colored, *colors, from:, to:, angle:, around:, all:)
        end

        gradient = Gradient.make(from || colors[0] || :crimson, to || colors[1] || :navy, angle || 0, around || false)
        return Asobi.change(self) { |art| Asobi.paint(art, [gradient], all:) }
      end

      return Value.part(self, :colored, *colors, all:) if colors.any?(Value)

      colors = [:crimson] if colors.empty?
      paints = colors.size == 1 ? [Color.css(colors.first)] : colors.map { Color.css(_1) }
      Asobi.change(self) { |art| Asobi.paint(art, paints, all:) }
    end

    # No fill, just the line.
    def outlined(color = :black, width: 1)
      line = Color.css(color) unless color.is_a?(Value)
      unless line && Check.plain?(width) && width >= 0
        return Value.part(self, :outlined, color, width:) if Value.any?(color, width)

        Check.number(width, word: :outlined, name: :width, example: "outlined(:black, width: 1)", min: 0)
      end
      Asobi.change(self) { |art| Asobi.put_style(art, { fill: "none", stroke: line, stroke_width: width.to_f }.freeze) }
    end

    # Keep the fill, add a line around it.
    def stroke(color = :black, width: 1)
      line = Color.css(color) unless color.is_a?(Value)
      unless line && Check.plain?(width) && width >= 0
        return Value.part(self, :stroke, color, width:) if Value.any?(color, width)

        Check.number(width, word: :stroke, name: :width, example: "stroke(:black, width: 1)", min: 0)
      end
      Asobi.change(self) { |art| Asobi.put_style(art, { stroke: line, stroke_width: width.to_f }.freeze) }
    end

    # 0 is invisible, 1 is solid.
    def opacity(value = 0.5)
      unless Check.plain?(value) && value >= 0 && value <= 1
        return Value.part(self, :opacity, value) if value.is_a?(Value)

        Check.number(value, word: :opacity, name: :value, example: "opacity(0.5)", min: 0, max: 1)
      end
      Asobi.change(self) { |art| Asobi.put_style(art, { opacity: value.to_f }.freeze) }
    end

    # --- effects -----------------------------------------------------------
    # Sizes are lengths in the picture, so effects scale with it.
    # The same effect given again replaces the old one.

    # A soft light around the edges, +size+ wide, in the picture's own
    # colours (or in +color+).  glowing, glowing(8), glowing(color: :gold)
    def glowing(size_ = nil, size: size_ || 4, color: nil)
      return Value.part(self, :glowing, size, color:) if Value.any?(size, color)

      Check.number(size, word: :glowing, name: :size, example: "glowing(size: 4)", min: 0)
      paint = color.nil? ? nil : Color.css(color)
      Asobi.change(self) { |art| Asobi.affect(art, :glow, { size: size.to_f, color: paint }.freeze) }
    end

    # Out of focus.  blurred, blurred(4)
    def blurred(amount_ = nil, amount: amount_ || 2)
      return Value.part(self, :blurred, amount) if amount.is_a?(Value)

      Check.number(amount, word: :blurred, name: :amount, example: "blurred(amount: 2)", min: 0)
      Asobi.change(self) { |art| Asobi.affect(art, :blur, amount.to_f) }
    end

    # How the picture mixes with what lies under it:
    # :screen (lighter where they overlap), :multiply (darker), :overlay,
    # :lighten, :darken, :difference, :normal.
    def blended(mode = :screen)
      name = mode.to_s.downcase
      unless (mode.is_a?(Symbol) || mode.is_a?(String)) && Effects::BLENDS.include?(name)
        raise Messages.error(ArgumentError, :bad_blend, got: Check.shown(mode),
                                                       modes: Effects::BLENDS.map { ":#{_1}" }.join(", "))
      end

      Asobi.change(self) { |art| Asobi.affect(art, :blend, name.freeze) }
    end

    # A soft shadow, +down+ and +right+ from the picture.
    def shadowed(down_ = nil, down: down_ || 2, right: 0, blur: 3, color: :black, opacity: 0.4)
      if Value.any?(down, right, blur, color, opacity)
        return Value.part(self, :shadowed, down, right:, blur:, color:, opacity:)
      end

      example = "shadowed(down: 2, right: 0, blur: 3)"
      Check.number(down, word: :shadowed, name: :down, example:)
      Check.number(right, word: :shadowed, name: :right, example:)
      Check.number(blur, word: :shadowed, name: :blur, example:, min: 0)
      Check.number(opacity, word: :shadowed, name: :opacity, example: "shadowed(opacity: 0.4)", min: 0, max: 1)
      shade = { right: right.to_f, down: down.to_f, blur: blur.to_f, color: Color.css(color), opacity: opacity.to_f }.freeze
      Asobi.change(self) { |art| Asobi.affect(art, :shadow, shade) }
    end

    # Only what shows through +shape+, as if through a window. The shape is
    # used where it is.  flower.clipped_by(circle(20))
    # Without a shape: a round window 0.8 of the picture's narrower side across.
    def clipped_by(shape = nil)
      if shape.nil? # a round window, 0.8 of the narrower side across
        box = defined?(Motion) ? Motion.extent(self) : Asobi.art(self).box(IDENTITY)
        box ||= Box.new(-10.0, -10.0, 10.0, 10.0)
        shape = Asobi.transform(Asobi.circle(radius: [[box.width, box.height].min * 0.4, 0.001].max),
                                Affine.translate(box.cx, box.cy))
      end
      Asobi.pair(self, shape) { |art, window| Asobi.affect(art, :clip, window) }
    end

    # A slice of the picture, cut like a piece of pie with its point on the
    # origin, laid round the circle as in a kaleidoscope. With mirror: true
    # each slice is 180 / slices degrees wide and lies next to its mirror
    # image, as between two mirrors: slices pairs in all, and they close
    # up for any number. With mirror: false the slices are 360 / slices
    # degrees wide and only turned.
    #
    #   flower.move(up: 10).kaleidoscope          6 pairs
    #   star.orbit(30).kaleidoscope(8)            a motion stays a motion
    #   flower.kaleidoscope(5, mirror: false)     5 turned copies
    #
    # The answer is a Many of the slices, clockwise from the top, so it can
    # be painted, turned or spun like any group. What you see is what lies
    # just right of straight up from the origin (around straight up with
    # mirror: false): move the picture first to choose it. A picture away
    # from the origin with nothing there, or only a corner, is seen by the
    # slice facing it instead, so a picture placed anywhere still becomes a
    # kaleidoscope.
    def kaleidoscope(slices_ = nil, slices: slices_ || 6, mirror: true)
      n = Check.whole(slices, word: :kaleidoscope, name: :slices, example: "kaleidoscope(6)", min: 2, max: Check::MOST_PARTS)
      raise Messages.error(ArgumentError, :bad_mirror, got: Check.shown(mirror)) unless [true, false].include?(mirror)

      Kaleidoscope.of(self, n, mirror)
    end

    # Earlier moments drawn under a moving picture, fainter and fainter.
    # A still picture has no past: it stays as it is.
    def trail(count_ = nil, count: count_ || 5, gap: nil)
      n = Check.whole(count, word: :trail, name: :count, example: "trail(count: 5, gap: 0.1)", min: 1, max: Check::MOST_PARTS)
      Check.number(gap, word: :trail, name: :gap, example: "trail(count: 5, gap: 0.1)", min: 0, of: :time) unless gap.nil?
      return self unless defined?(Motion)

      found = Motion.reach(self)
      found.is_a?(Motion) ? found.trail(count: n, gap:) : self
    end

    # --- arranging ---------------------------------------------------------
    # The words of Asobi::Many work on every picture: a single picture is a
    # group of one, so circle.in_ring or heart.scattered just work.
    ARRANGING = %i[in_row in_column in_grid in_ring in_fan in_spiral scattered change_each].freeze

    ARRANGING.each do |word|
      define_method(word) do |*args, **options, &block|
        Asobi.change(self) { |art| Many.of(art).public_send(word, *args, **options, &block) }
      end
    end

    # --- measuring ---------------------------------------------------------

    # Measured in one Memo.during, so a part met many times (the picture
    # every slice of a kaleidoscope shares) is measured once.
    def bounds = Memo.during { Asobi.art(self).box(IDENTITY) } || Box.new(0.0, 0.0, 0.0, 0.0)
    def width = bounds.width
    def height = bounds.height

    # --- leaving Ruby ------------------------------------------------------

    def to_svg(**options) = SVG.document(Asobi.art(self), **Screen.for_svg(options))

    # The SVG of this picture alone, without the page around it (what one
    # frame of a reel is). Asobi::SVG writes it; the picture only asks.
    # Written in one Memo.during, so a part met many times is written once.
    def svg = Memo.during { SVG.with_photos(SVG.fragment(Asobi.art(self))) }

    def save(path, **options)
      saver = SAVERS[File.extname(path.to_s).downcase]
      unless saver
        raise Messages.error(ArgumentError, :bad_save, got: Check.shown(path), kinds: SAVERS.keys.join(" / "))
      end

      saver.call(self, path.to_s, **options)
      path
    end
  end

  # Marker for the built-in picture values. Each answers box(affine) (its
  # bounding box under a transform, or nil when empty); Asobi::Drawing
  # knows how to draw each kind.
  module Node
    def to_art = self

    # The picking words of Asobi::Many work on asobi's own single pictures
    # too: a picture is a group of one, so circle.select.with_index { ... }
    # is a Many of that circle (and not Kernel#select). They live here, not
    # in Asobi::Art, because your own classes include Art: a Struct or an
    # Enumerable of yours keeps its own select, first and the rest. (Many
    # defines its own; Motion has none.)
    PICKING = %i[first last take drop select filter reject].freeze

    PICKING.each do |word|
      define_method(word) do |*args, &block|
        Many.of(self).public_send(word, *args, &block)
      end
    end
  end

  # Marks the pictures that are a shape and nothing more (a Circle, a Path
  # ...): not styled, not moved, not a group.
  module Bare; end

  class << self
    # Ask anything to become a picture.
    #
    #   Asobi.art(8)                       a disc of radius 8
    #   Asobi.art([3, 1, 4], as: star)     three stars in a row
    #   Asobi.art(planet)                  whatever planet.to_art answers
    def art(object, as: nil) = Convert.follow(object, as) { _1.is_a?(Node) }

    # The one door every two-picture word goes through (on, under, +,
    # beside, above). Later parts of asobi widen it to pictures in motion.
    def pair(a, b) = yield(art(a), art(b))

    # +a+ :on or :under +b+: a group of the two, the lower one first.
    def stack(a, b, way) = pair(a, b) { |x, y| Many.new(way == :on ? [y, x] : [x, y]) }

    # The one door every list of things goes through on its way to becoming
    # pictures (Array, Range and Hash to_art, change_each ...).
    def gather(things, as: nil) = yield(things.to_a.map { art(_1, as:) })

    # The one door every one-picture word (move, colored, repeat ...) goes
    # through.
    def change(thing) = yield(art(thing))

    # --- building blocks for the words -------------------------------------

    # Apply an affine transform. A Many passes it on to each of its
    # pictures, so it stays a Many you can still arrange; its own effects
    # and gradient are moved, turned and resized to match.
    #
    # A move of nothing (a turn at the start of its loop) leaves a picture
    # as it is, but a blended one stays a picture inside a picture: an
    # effect put around what moves goes around the blend, and would else
    # take it in at that one moment (a blend is outermost in its style).
    def transform(node, matrix)
      case node
      when Room then node.transformed(matrix)
      when Many then Many.made(node.change_items { transform(_1, matrix) }.freeze, Style.transform(node.style, matrix))
      when Transformed
        combined = matrix * node.matrix
        combined.identity? && !blended?(node.art) ? node.art : Transformed.new(node.art, combined)
      else
        matrix.identity? && !blended?(node) ? node : Transformed.new(node, matrix)
      end
    end

    # Is +node+ a picture with a blend of its own?
    def blended?(node) = node.is_a?(Styled) && Style.has?(node.style, :blend)

    # Change the style of a picture. The block gets the current style Hash
    # and answers the new one. Styling the same picture again replaces what
    # was there: the latest word wins.
    def restyle(node, &edit)
      case node
      when Room then node.restyled(&edit)
      when Transformed then Transformed.new(restyle(node.art, &edit), node.matrix)
      when Styled
        # Effects put around a moved picture stay outside; colours go in.
        return Styled.made(restyle(node.art, &edit), node.style) if Style.effects_only?(node.style) ||
                                                                    (Clock::Traced.copy?(node) && Clock.opacity_kind(edit) == :keep)
        return node.art.restyled(node.style, &edit) if node.art.is_a?(Clock::HoleArt) # (what is in it has a look too)

        Styled.made(node.art, Style.clean(edit.call(node.style)))
      when Many then Many.made(node.items, Style.clean(edit.call(node.style)), node.nesting)
      when Clock::Ticking, Clock::Traced then node.restyled(&edit)
      else Styled.made(node, Style.clean(edit.call({})))
      end
    end

    # Put +style+ on a picture, over the style it has (as restyle does). It
    # is a frozen Hash with its keys in the order of Style::ORDER.
    def put_style(node, style)
      return Styled.made(node, style) if node.is_a?(Bare)

      restyle(node) { _1.merge(style) }
    end

    # Paint with one colour, or (on a Many) cycle several over its pictures.
    # A picture that is only a line (fill: none) gets its line recoloured.
    # Colours inside a Many are kept; with +all+ they are painted over too
    # (see paint_all).
    def paint(node, colors, all: false)
      return Styled.made(node, { fill: colors.first }.freeze) if node.is_a?(Bare)
      return node.painted(colors, all) if node.is_a?(Room) || node.is_a?(Clock::Ticking)
      return paint_all(node, colors) if all

      case node
      when Transformed
        # A gradient keeps the direction it was given as seen from outside.
        if colors.any?(Gradient)
          colors = colors.map { _1.is_a?(Gradient) ? _1.through(node.matrix.inverse_linear) : _1 }
        end
        Transformed.new(paint(node.art, colors), node.matrix)
      when Styled
        return Styled.made(paint(node.art, colors), node.style) if Style.effects_only?(node.style) || Clock::Traced.copy?(node)
        return node.art.painted(colors, false, worn: node.style) if node.art.is_a?(Clock::HoleArt)

        Styled.made(node.art, Style.clean(Style.paint(node.style, colors.first)))
      when Many
        if colors.size == 1
          return Many.made(node.items, Style.clean(Style.paint(node.style, colors.first)), node.nesting)
        end

        items = node.items.each_with_index.map { |item, i| paint(item, [colors[i % colors.size]]) }
        Many.made(items.freeze, node.style)
      when Clock::Traced then node.painted(colors)
      else
        restyle(node) { |s| Style.paint(s, colors.first) }
      end
    end

    # Paint so that the latest colour wins all the way in (colored(all: true)).
    # One colour sits on the group and clears the colours inside, so they
    # take it (see clear_paint). Several colours paint each picture of a
    # Many that way in turn, and an outlined Many stays lines. On a single
    # picture it is the same as paint.
    #
    # +seen+ keeps what was already cleared, for each colour: a picture used
    # many times is cleared once, and a reacting part stays one part.
    def paint_all(node, colors, seen = Hash.new { |notes, color| notes[color] = {}.compare_by_identity })
      color = colors.first
      case node
      when Room then node.painted(colors, true)
      when Clock::Ticking then node.painted(colors, true, seen)
      when Transformed
        inside = colors.map { _1.is_a?(Gradient) ? _1.through(node.matrix.inverse_linear) : _1 }
        Transformed.new(paint_all(node.art, inside, seen), node.matrix)
      when Styled
        return Styled.new(paint_all(node.art, colors, seen), node.style) if Style.effects_only?(node.style)
        return node.art.painted(colors, true, worn: node.style) if colors.size > 1 && node.art.is_a?(Clock::HoleArt) # (it may be a group)

        Styled.new(clear_paint(node.art, color, seen[color]), Style.paint(node.style, color))
      when Many
        if colors.size == 1
          return Many.new(node.items.map { clear_paint(_1, color, seen[color]) }, Style.paint(node.style, color))
        end

        lines = Style.line_only?(node.style)
        items = node.items.each_with_index.map do |item, i|
          c = colors[i % colors.size]
          next paint_all(item, [c], seen) unless lines

          restyle(clear_paint(item, c, seen[c])) { |s| s.merge(fill: "none", stroke: c) }
        end
        # The group's own fill would cover them (a gradient is one sheet).
        Many.new(items, node.style[:fill] == "none" ? node.style : node.style.except(:fill))
      else
        restyle(clear_paint(node, color, seen[color])) { |s| Style.paint(s, color) }
      end
    end

    # The inside of a picture painted with paint_all: fill colours are
    # dropped, so the colour around shows through, and a picture that is
    # only a line gets +color+ as its line (with no +color+, or a gradient,
    # it keeps its own). A reacting part is cleared at every moment of its
    # motion. What does not change is answered as it is.
    def clear_paint(node, color, seen = {}.compare_by_identity)
      seen[node] ||=
        case node
        when Transformed
          art = clear_paint(node.art, color, seen)
          art.equal?(node.art) ? node : Transformed.new(art, node.matrix)
        when Shared # still one picture for every slice (seen keeps the answer)
          art = clear_paint(node.art, color, seen)
          art.equal?(node.art) ? node : node.class.new(art)
        when Styled
          art = clear_paint(node.art, color, seen)
          style = Style.clear_paint(node.style, color)
          if art.equal?(node.art) && style.equal?(node.style) then node
          elsif style.empty? then art
          else Styled.new(art, style)
          end
        when Many
          items = node.change_items { clear_paint(_1, color, seen) }
          style = Style.clear_paint(node.style, color)
          same = style.equal?(node.style) && items.each_with_index.all? { |item, i| item.equal?(node.items[i]) }
          same ? node : Many.new(items, style)
        when Room then node.cleared(color, seen)
        when Clock::Ticking then node.cleared(color, seen) # (a value's part too, before the other Reactions)
        when Reaction then clear_reaction(node, color)
        else node
        end
    end

    # A reacting part cleared at every moment of its motion (see
    # clear_paint). When clearing its frames changes nothing, it stays as
    # it is, so it is still the same part.
    def clear_reaction(reaction, color)
      return reaction if reaction.pictures.all? { clear_paint(_1, color).equal?(_1) }

      motion = Asobi.change(reaction.motion) { |art| clear_paint(art, color) }
      Reaction.new(**reaction.to_h, motion:)
    end

    # The all: of colored and shift_color: true or false, or a teaching error.
    def all_option(value, word:, example:)
      unless [true, false].include?(value)
        raise Messages.error(ArgumentError, :bad_all, word:, example:, got: Check.shown(value))
      end

      value
    end

    # Put an effect (:glow, :blur, :shadow, :clip, :blend) on a picture. The
    # same effect again replaces the old one.
    def affect(node, key, value)
      case node
      when Room then node.affected(key, value)
      when Many then Many.made(node.items, Style.affect(node.style, key, value), node.nesting)
      when Styled then Styled.made(Effects.strip(node.art, key), Style.affect(node.style, key, value))
      when ValuePart then node.affected(key, value)
      else Styled.made(Effects.strip(node, key), Style.affect(Style::NONE, key, value))
      end
    end

    # Numbers written short: no trailing zeros, never "-0".
    def fmt(number)
      return number.to_s if number.is_a?(Integer) && number.abs < 1_000_000_000_000 # (above, a Float may round it)

      rounded = number.to_f.round(3)
      whole = rounded.to_i
      rounded == whole ? whole.to_s : rounded.to_s
    end

    # Text safe to put inside markup (SVG, HTML): & < > " written out.
    def escape(text)
      text.to_s.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;").gsub('"', "&quot;")
    end

    private

    def describe(object)
      text = object.inspect
      text = "#{text[0, 40]}..." if text.size > 43
      "#{text} (#{object.class})"
    end
  end

  # Styles are small frozen Hashes: :fill, :stroke, :stroke_width, :opacity,
  # and :effects (an ordered Hash of glow, blur, shadow, clip, blend). Fill
  # and stroke are CSS colour strings or a Gradient (or, for a photo in its
  # own colours, a fill that is OWN).
  module Style
    # +spread+: the Box a gradient spreads over, when that is not the box
    # of what it paints: a gradient on a moving picture is one sheet over
    # its room (see Asobi::Room#painted). Only with a gradient.
    ORDER = %i[fill stroke stroke_width opacity effects spread].freeze
    PAINT = %i[fill stroke stroke_width opacity].freeze

    NONE = {}.freeze # of a picture that was given no look

    # The fill of a photo in its own colours (image). It stands where
    # colored writes a colour, so the rules for colours are its rules too:
    # a colour given to the photo itself takes its place, one given to a
    # group around it does not, unless with all: true. No CSS colour is
    # called that, so colored cannot say it.
    OWN = "own"

    module_function

    # Only the keys of ORDER, in that order. (Written out: a picture gets
    # here every time a word gives it another look.)
    def clean(style)
      kept = {}
      kept[:fill] = style[:fill] if style.key?(:fill)
      kept[:stroke] = style[:stroke] if style.key?(:stroke)
      kept[:stroke_width] = style[:stroke_width] if style.key?(:stroke_width)
      kept[:opacity] = style[:opacity] if style.key?(:opacity)
      kept[:effects] = style[:effects] if style.key?(:effects)
      if style.key?(:spread) && (kept[:fill].is_a?(Gradient) || kept[:stroke].is_a?(Gradient))
        kept[:spread] = style[:spread]
      end
      kept.freeze
    end

    # A picture that is only a line: no fill, but a line.
    def line_only?(style) = style[:fill] == "none" && stroked?(style)

    # Colour a picture: its fill, or its line when it has no fill.
    def paint(style, color)
      line_only?(style) ? style.merge(stroke: color) : style.merge(fill: color)
    end

    # An effect added to the others (see Asobi.affect).
    def affect(style, key, value)
      clean(style.merge(effects: Effects.put(style[:effects], key, value)))
    end

    # The style inside a picture painted with all: true (see
    # Asobi.clear_paint): no fill of its own, so the colour around shows
    # through, or, for a line only, +color+ as its line (when it is a
    # colour, not nil or a gradient).
    def clear_paint(style, color)
      if line_only?(style)
        color.is_a?(String) ? style.merge(stroke: color) : style
      elsif style[:fill] && style[:fill] != "none"
        style.except(:fill)
      else
        style
      end
    end

    # Does it have the effect +key+ (or an :opacity)?
    def has?(style, key) = key == :opacity ? style.key?(key) : style[:effects]&.key?(key)

    def stroked?(style) = style[:stroke] && style[:stroke] != "none"
    def stroke_width(style) = style[:stroke_width] || 1.0

    # The box of a group's pictures under +m+ (nil: nothing to see) with the
    # line of its +style+ around them. A picture that was made bigger has its
    # line made bigger with it: ((circle + star).scale(4).outlined(width: 3)).
    def around(items, style, m)
      inner = Box.union(items.map { _1.box(m) })
      return inner unless inner && stroked?(style)

      half = stroke_width(style) / 2.0
      Box.union([inner.grow_under(m, half), *items.filter_map { thicker(_1, m, half) }])
    end

    # The box of what in +node+ was made bigger, with the line of the group
    # around it (+half+ of its width); nil when there is nothing like that.
    def thicker(node, m, half, bigger = false)
      case node
      when Transformed then thicker(node.art, m * node.matrix, half, bigger || Room.most_stretch(node.matrix) > 1.000001)
      when Styled, Many
        return if node.style.key?(:stroke) || (node.is_a?(Many) && node.deep?) # (a line of its own)

        inside = node.is_a?(Many) ? Box.union(node.layers.filter_map { thicker(_1, m, half, bigger) }) : thicker(node.art, m, half, bigger)
        Effects.grow(inside, node.style[:effects], m)
      when Room, Reaction, Clock::Ticking, Shared # (a moving picture: what it holds at this moment)
        times = thickest(node)
        bigger || times > 1.000001 ? node.box(m)&.grow_under(m, half * times) : nil
      else bigger ? node.box(m)&.grow_under(m, half) : nil
      end
    end

    # How many times thicker than itself the line of a group gets in +node+.
    def thickest(node)
      case node
      when Transformed
        inner = thickest(node.art)
        return inner if node.matrix.translation?

        times = Room.most_stretch(node.matrix)
        times > 1.0 ? inner * times : inner
      when Styled then node.style.key?(:stroke) ? 1.0 : thickest(node.art)
      when Many
        most = 1.0
        return most if node.style.key?(:stroke) || node.deep?

        node.layers.each { |layer| most = times if (times = thickest(layer)) > most }
        most
      when Circle, Path, Rect, Ellipse, Text then 1.0 # (most of what there is)
      when Room then node.lined? ? 1.0 : node.times
      when Shared then Memo.recall(:thickest, node) { thickest(node.art) }
      when Reaction
        m = node.motion
        m.respond_to?(:widest) ? m.widest : m.scale_bound(node.room_range)
      when Clock::Word
        inner = thickest(node.child)
        node.is == "pulse" ? inner * Motion.pulse_times(node.params) : inner
      when Clock::Frames then [node.child ? thickest(node.child) : 1.0, node.frame.core.times].max
      when Clock::React, Clock::Later then thickest(node.child)
      when Clock::Ticking then node.respond_to?(:children) ? node.children.map { thickest(_1) }.max || 1.0 : 1.0 # (holes)
      else 1.0
      end
    end
    def effects_only?(style) = style.key?(:effects) && (style.keys & PAINT).empty?
    # Only colours, lines and opacity: no effects and no gradient (a
    # gradient is only ever a fill or a stroke).
    def plain?(style) = !style.key?(:effects) && !style[:fill].is_a?(Gradient) && !style[:stroke].is_a?(Gradient)

    # The style after the picture it belongs to is moved by +matrix+ (used
    # by a Many, whose pictures are moved one by one).
    def transform(style, matrix)
      return style if plain?(style)

      changed = style.to_h do |key, value|
        case value
        when Gradient then [key, value.through(matrix)]
        when Box then [key, Clock.room_box(value, matrix)]
        else [key, key == :effects ? Effects.transform(value, matrix) : value]
        end
      end
      changed.freeze
    end
  end

  # Points of a picture by name, for the words that work around a point
  # (rotate(around:), scale(from:)) and for the ones that line pictures
  # up (in_row and in_column align:, beside, above).
  #
  # A named point is a point of the picture's own box, as bounds gives it
  # (glow and shadow included); y grows downwards, so :top is the top edge.
  # :origin is the origin whatever the picture, and an empty picture has
  # every point there. A picture in motion uses its room, so the point stays
  # put while it plays; one that follows a value (rect(8, 10 + low * 40))
  # its box where the value is, as if it was written with that number.
  module Anchor
    POINTS = %i[origin center top bottom left right top_left top_right bottom_left bottom_right].freeze
    # Where pictures meet across a row, and across a column.
    ROW = %i[top center bottom].freeze
    COLUMN = %i[left center right].freeze
    ORIGIN = [0.0, 0.0].freeze

    module_function

    # A name from POINTS (a Symbol or a String) or a point [x, y] of two
    # numbers (answered as Floats). Anything else is a teaching error.
    def check(anchor, word:, name:, example:)
      return anchor if anchor.is_a?(Symbol) && POINTS.include?(anchor)

      if anchor.is_a?(Array)
        return anchor.map(&:to_f).freeze if anchor.size == 2 && anchor.all? { Check.number?(_1) }
      elsif POINTS.include?(key = name_of(anchor))
        return key
      end

      raise Messages.error(ArgumentError, :bad_anchor, word:, name:, example:, got: Check.shown(anchor),
                                                       names: list(POINTS), hint: suggestion(anchor, POINTS))
    end

    # Where the checked +anchor+ is for +art+: [x, y].
    def point(art, anchor)
      return anchor if anchor.is_a?(Array)
      return ORIGIN if anchor == :origin

      box = art.box(IDENTITY)
      return ORIGIN unless box

      x =
        case anchor
        when :left, :top_left, :bottom_left then box.x0
        when :right, :top_right, :bottom_right then box.x1
        else box.cx
        end
      y =
        case anchor
        when :top, :top_left, :top_right then box.y0
        when :bottom, :bottom_left, :bottom_right then box.y1
        else box.cy
        end
      [x, y]
    end

    # +matrix+ working around the +anchor+ of +art+ instead of the origin.
    # Around the origin it is the matrix itself, exactly.
    def apply(matrix, art, anchor)
      return matrix if anchor == :origin

      x, y = point(art, anchor)
      return matrix if x.zero? && y.zero?

      Affine.translate(x, y) * matrix * Affine.translate(-x, -y)
    end

    # +art+ changed by +matrix+ around its +anchor+.
    def around(art, matrix, anchor)
      (Value.around(art, matrix, anchor) if anchor.is_a?(Symbol) && anchor != :origin) ||
        Asobi.transform(art, apply(matrix, art, anchor))
    end

    # The align: of a row (:top, :center, :bottom) or of a column (:left,
    # :center, :right), as a Symbol. Anything else is a teaching error that
    # says which names fit, and where a name of the other direction belongs.
    def align(value, word:, along:, example:)
      fits, others, elsewhere = along == :row ? [ROW, COLUMN, :align_in_a_row] : [COLUMN, ROW, :align_in_a_column]
      key = name_of(value)
      return key if fits.include?(key)

      said = { word:, example:, got: Check.shown(value), names: list(fits) }
      raise Messages.error(ArgumentError, elsewhere, **said) if others.include?(key)

      raise Messages.error(ArgumentError, :bad_align, **said, hint: suggestion(value, fits))
    end

    def name_of(value) = value.is_a?(Symbol) || value.is_a?(String) ? value.to_s.downcase.to_sym : nil
    def list(names) = names.map { ":#{_1}" }.join(", ")

    # " (did you mean :center?)" for a near miss such as :centre, else "".
    def suggestion(value, names)
      key = name_of(value)
      return "" if key.nil? || key.empty? || !defined?(DidYouMean::SpellChecker)

      found = DidYouMean::SpellChecker.new(dictionary: names.map(&:to_s)).correct(key.to_s).first
      found ? Messages.text(:did_you_mean, name: found) : ""
    end
  end

  # A window whose edges tile: the window of one slice of a kaleidoscope.
  # Neighbouring slices meet edge to edge, so where a seam crosses a pixel
  # the two windows share it, and drawn added up (see Drawing, :tiles) the
  # two shares make the whole pixel: nothing shows along the seams, whether
  # the picture is solid, see-through or glowing. As the window of a clip
  # the drawing says so (tile: true, see Asobi::Drawing); anywhere else it
  # is simply its picture.
  #
  # +plan+: the window that the picture's box asks for, where +art+ is wider
  # to leave room for letters (nil: +art+ itself; see Asobi::Kaleidoscope).
  # Pictures are lined up and shown by the plan; +art+ is a note beside its
  # box (Box#words).
  Tiling = Data.define(:art, :plan) do
    include Art
    include Node
    undef_method :with

    def initialize(art:, plan: nil) = super

    def box(m) = plan ? plan.box(m).with_words(art.box(m)) : art.box(m)
  end

  # A picture drawn several times in one frame: the picture a kaleidoscope
  # shows in every slice. A renderer may write it once and draw each copy
  # as a reference to it (SVG: one definition and a <use> per slice), so
  # the frame is about as big as the picture, not slices times bigger. The
  # drawing says so (painter.shared, see Asobi::Drawing); anything else
  # about it is simply its picture.
  Shared = Data.define(:art) do
    include Art
    include Node
    undef_method :with

    # Every slice measures the picture under its own matrix, and in a
    # kaleidoscope of a kaleidoscope the picture inside is measured under
    # every product of the slices' matrices: slices to the power of the
    # depth. Those products are only the same few turns and mirror images,
    # apart from rounding, so while a picture is measured or drawn
    # (Memo.during) each is worked out once.
    def box(m)
      boxes = Memo.recall(:shared_box, self) { {} }
      key = Kaleidoscope.key(m)
      boxes.fetch(key) { boxes[key] = art.box(m) }
    end
  end

  # How kaleidoscope cuts a picture and lays the slices round (see
  # Art#kaleidoscope).
  #
  # The window is the wedge cut down to the picture's box, a little grown:
  # the picture lies inside its box, so nothing of it is lost, and each
  # slice measures (bounds) about as big as what it shows.
  #
  # The box of words is an estimate: letters may reach out of it. So words
  # are cut by a wider window, the wedge cut down to all that the letters may
  # reach (Box#whole). It has the same straight edges; only its far side is
  # further out. Where the slices look and how big they are goes by the box
  # all the same (the plan of the window: see Asobi::Tiling).
  #
  # Each slice is one and the same picture object (the picture, thinned to
  # what the window can show), turned, or mirrored and turned, into its
  # place. It is marked as shared (Asobi::Shared), so SVG writes it once per
  # frame and draws every slice as a <use> of it. Each slice has its
  # own window, already in place, and the windows tile (Asobi::Tiling):
  # the corners on a seam are worked out once, from the seam's own angle
  # and distance, so the two windows that meet there have exactly the same
  # numbers. (One shared window turned into place would not do: an SVG
  # matrix keeps three decimals, so two turned copies of one edge miss each
  # other by about a hundredth of a pixel, and now and then a pixel falls
  # in both windows or in neither.)
  module Kaleidoscope
    # Of a picture away from the origin, the first slice has a few crumbs, or
    # nothing, when it sees less than this much of what the slice facing it
    # does (see facing).
    CRUMBS = 0.08

    # The window of the first slice, before it is put in its place: its
    # +corners+, and the +room+ (a Box) the wedge is cut down to. +wide+: the
    # same with room for all that letters may reach (nil when there is
    # nothing to reach further).
    Sight = Data.define(:room, :corners, :wide)

    module_function

    # Cutting measures the picture, and a kaleidoscope inside measures its
    # shared picture again and again (see Shared#box): all of it is one
    # Memo.during, so each box is worked out once.
    def of(thing, slices, mirror) = Memo.during { cut(thing, slices, mirror) }

    def cut(thing, slices, mirror)
      count = mirror ? slices * 2 : slices
      width = 360.0 / count
      first = mirror ? 0.0 : -width / 2 # where the first slice starts, clockwise from straight up
      # The same windows at every moment: big enough for the whole loop.
      seen = facing(thing, slices, mirror, count, width, first)
      seen &&= looking(thing, seen, slices, mirror, count, width, first)
      return Asobi.change(thing) { Many.new([]) } if seen.nil?

      j, sight = seen
      places = places(slices, mirror)
      clips = places.each_with_index.map do |m, k|
        plan, wide = [sight, sight.wide].compact.map do |s|
          Path.polyline(placed(s.corners, m, k, room: s.room, count:, width:, first:, mirror:), closed: true)
        end
        Effects.put(nil, :clip, wide ? Tiling.new(wide, plan) : Tiling.new(plan))
      end
      moves = j.zero? ? places : Array.new(count) { |k| move(k, j, slices, mirror) }
      back = j.zero? ? IDENTITY : undo(j, slices, mirror)
      Asobi.change(thing) do |art|
        inside = Shared.new(thin(art, sight, back))
        # Each a layer of its own, so a clip the picture already has stays.
        cut = moves.each_with_index.map do |m, k|
          Styled.new(m.identity? ? inside : Transformed.new(inside, m), { effects: clips[k] })
        end
        Many.new(cut)
      end
    end

    # [j, sight]: which slice looks at the picture, and its window as the
    # first slice holds it (a Sight; nil when there is nothing to see).
    # Usually the first slice, just right of straight up. When the
    # picture's box misses that wedge, or lies away from the origin with
    # only a corner in it, the slice facing the middle of the box (or,
    # failing that, the nearest one that catches some of it): the picture is
    # turned back by that slice's place, cut as usual, and every slice is
    # laid round from there, so the slice where the picture lies shows it
    # just as it is.
    def facing(thing, slices, mirror, count, width, first)
      box = extent(thing, IDENTITY)
      return nil unless box

      middle = ((Math.atan2(box.cx, -box.cy) * 180 / Math::PI) - first) % 360
      start = (middle / width).floor % count
      first_sees = sees?(box, width, first)
      j = at_every_value(thing, count, width, first)
      return seen(extent(thing, undo(j, slices, mirror)), mirror, width, first, j) if j
      return seen(box, mirror, width, first, 0) if first_sees && !crumbs?(box, start, width, first)

      nearest = (0...count).flat_map { [start + _1, start - _1] }.map { _1 % count }.uniq - [0]
      nearest.each do |j|
        turned = extent(thing, undo(j, slices, mirror))
        return seen(turned, mirror, width, first, j) if turned && sees?(turned, width, first)
      end
      first_sees ? seen(box, mirror, width, first, 0) : nil
    end

    # A picture that follows a value: the box above is that of all it can be,
    # and where the first slice sees that, there may be nothing at a value
    # (circle(6 + by(:slider, :size) * 14).move(right: 20)). Then the slice
    # that sees the picture at the most of its values; nil when that is the
    # first one, and for any other picture.
    def at_every_value(thing, count, width, first)
      return unless defined?(Value) && (part = Value.whole(thing))

      boxes = part.motion.boxes.compact
      starts = boxes.map { |box| ((((Math.atan2(box.cx, -box.cy) * 180 / Math::PI) - first) % 360) / width).floor % count }
      sees = lambda do |j|
        boxes.zip(starts).count { |box, start| sees?(box, width, first + (j * width)) && !crumbs?(box, start, width, first, j) }
      end
      return if boxes.empty? || sees[0] == boxes.size

      best = [0, *starts.tally.sort_by { -_2 }.map(&:first)].max_by.with_index { |j, i| [sees[j], -i] }
      best unless best.zero?
    end

    # What facing answers goes by the box of the picture, and there may be
    # nothing of the picture itself in that corner of its box (star(5, 25)
    # .move(right: 30), two dots one over the other). Then the slice that sees
    # most of it, asked of each picture of a group and along the slice's edges.
    # Words count by the band that nearly all their letters fill (Text#band),
    # and a part of that smaller than half a letter may be a gap.
    def looking(thing, seen, slices, mirror, count, width, first)
      pieces = pieces(thing)
      boxes = pieces.filter_map { |piece, _| piece.(IDENTITY) }
      sees = ->(k, (piece, least, lies)) { [glimpse(piece, first + (k * width), width, lies) - least, 0].max }
      return seen if boxes.empty? || boxes.any?(&:words) || pieces.any? { sees.(seen[0], _1).positive? }

      towards = [Box.union(boxes), *boxes].map { |b| ((((Math.atan2(b.cx, -b.cy) * 180 / Math::PI) - first) % 360) / width).floor % count }.uniq
      most, best = towards.map.with_index { |k, i| [pieces.sum { sees.(k, _1) }, -i, k] }.max.values_at(0, 2)
      return seen unless most.positive?

      seen(extent(thing, undo(best, slices, mirror)), mirror, width, first, best) || seen
    end

    # The pictures of a group: for each, what answers its box once moved by a
    # matrix, how much of that may be seen and still be nothing, and how far
    # it is turned (words). A motion, a picture with an effect and a big crowd
    # are one.
    MOST_PIECES = 200

    def pieces(thing)
      whole = [[->(m) { extent(thing, m) }, 0.01]]
      return whole if defined?(Motion) && Motion.reach(thing).is_a?(Motion)

      found = []
      waiting = [[Asobi.art(thing), IDENTITY]]
      while (art, m = waiting.pop)
        case art
        when Space then next # (nothing to see)
        when Text then found << [art, m] unless art.string.strip.empty?
        when Transformed then waiting << [art.art, m * art.matrix]
        when Styled, Many
          if art.style[:opacity]&.zero? then next
          elsif !Style.plain?(art.style) then found << [art, m]
          elsif art.is_a?(Styled) then waiting << [art.art, m]
          else waiting.concat(art.items.map { [_1, m] })
          end
        else found << [art, m]
        end
        return whole if found.size + waiting.size > MOST_PIECES
      end
      found.map do |art, m|
        next [->(turn) { art.box(turn * m) }, 0.01] unless art.is_a?(Text)

        size = art.size * art.size * ((m.a * m.d) - (m.b * m.c)).abs
        [->(turn) { art.band(turn * m) }, size * 0.1, Math.atan2(m.b, m.a) * 180 / Math::PI]
      end
    end

    # How much of +piece+ the wedge from +from+ may show: the part of its box
    # there that is also in its box as it lies along either edge (and along
    # words that are turned by +lies+).
    def glimpse(piece, from, width, lies = nil)
      return 0 unless (box = piece.(IDENTITY))

      [from, from + width, *lies].reduce(window(box, from, from + width)) do |corners, degrees|
        next corners if corners.size < 3

        turn = Affine.rotate(-degrees)
        next [] unless (b = piece.(turn)) # (a window that leaves nothing of it)

        [[turn.a, turn.c, b.x1], [-turn.a, -turn.c, -b.x0], [turn.b, turn.d, b.y1], [-turn.b, -turn.d, -b.y0]]
          .reduce(corners) { |polygon, (nx, ny, c)| keep(polygon, nx, ny, c) }
      end.then { |corners| corners.size < 3 ? 0 : area(corners) }
    end

    # Is there next to nothing of this box, away from the origin, in the first
    # slice's wedge (or in that of slice +own+), beside what slice +j+ sees,
    # which faces the middle of it?
    def crumbs?(box, j, width, first, own = 0)
      return false if box.x0 <= 0 && box.x1 >= 0 && box.y0 <= 0 && box.y1 >= 0

      here, there = [own, j].map { |k| area(window(box, first + (k * width), first + ((k + 1) * width))) }
      here < there * CRUMBS
    end

    def area(corners)
      corners.each_with_index.sum { |(x, y), i| (corners[i - 1][0] * y) - (x * corners[i - 1][1]) }.abs / 2
    end

    # Does the first slice's wedge catch some of this box? Asked of the box
    # itself (a little grown), not of the room made even for mirror: false,
    # which may reach over the origin where there is nothing to see.
    def sees?(box, width, first) = window(room(box, true), first, first + width).size >= 3

    def seen(box, mirror, width, first, j)
      whole = box.whole
      wide = sight(whole, mirror, width, first) unless whole == box
      sight = sight(box, mirror, width, first, wide)
      sight.corners.size >= 3 ? [j, sight] : nil
    end

    def sight(box, mirror, width, first, wide = nil)
      room = room(box, mirror)
      Sight.new(room, window(room, first, first + width), wide)
    end

    # The box of the picture moved by +m+, over the whole loop of a motion.
    def extent(thing, m)
      return Asobi.art(thing).box(m) unless defined?(Motion)

      Motion.extent(m.identity? ? thing : Asobi.change(thing) { Transformed.new(_1, m) })
    end

    # Slice +k+'s place as [degrees, mirrored?]: turned clockwise by
    # degrees, after a mirror image across straight up when mirrored.
    def place(k, slices, mirror)
      return [k * 360.0 / slices, false] unless mirror

      span = 180.0 / slices
      k.even? ? [k * span, false] : [(k + 1) * span, true]
    end

    def turn(degrees, mirrored) = mirrored ? Affine.rotate(degrees) * Affine.scale(-1.0, 1.0) : Affine.rotate(degrees)

    # Slice +j+'s place undone: it takes slice j's wedge to the first's. A
    # mirror image is its own undoing.
    def undo(j, slices, mirror)
      degrees, mirrored = place(j, slices, mirror)
      turn(mirrored ? degrees : -degrees, mirrored)
    end

    # Where slice +k+ goes when slice +j+ looks at the picture: slice j's
    # place undone, then slice k's, as one turn (and mirror).
    def move(k, j, slices, mirror)
      return IDENTITY if k == j

      to, to_mirrored = place(k, slices, mirror)
      from, from_mirrored = place(j, slices, mirror)
      from = -from unless from_mirrored
      turn(to_mirrored ? to - from : to + from, to_mirrored ^ from_mirrored)
    end

    # +art+ without the pictures of its groups that cannot show through the
    # window (a Sight), so each slice carries only what it shows (a
    # scattered crowd shrinks to the few in the wedge). Nothing you see
    # changes: only a group with a plain style is thinned (a glow
    # reaches past each picture and a gradient spans the whole group), and
    # a picture with a reacting part always stays (its sound still plays).
    #
    # +done+: the groups of a deep group already thinned (see Many#deep?).
    def thin(art, sight, m = IDENTITY, done = nil)
      return done[art] if done&.key?(art)

      case art
      when Room then art.thinned(sight, m)
      when Many
        return art unless Style.plain?(art.style)

        if art.deep? && done.nil?
          done = {}.compare_by_identity
          Many.inside_out(art.items) { done[_1] = thin(_1, sight, m, done) if Many.plain?(_1) }
        end
        kept = art.items.filter_map do |item|
          # a moving part is thinned as its picture now is, as 0.3 did
          next thin(item, sight, m, done) if seen?((item.is_a?(Room) ? item.art : item).box(m), sight)
          next item if reacting?(item)

          item.away if item.is_a?(Room) && seen?(item.box(m), sight) # (it may come into the window later)
        end
        kept.size == art.size && kept.each_with_index.all? { |item, i| item.equal?(art.items[i]) } ? art : Many.new(kept, art.style)
      when Transformed
        inner = thin(art.art, sight, m * art.matrix)
        inner.equal?(art.art) ? art : Transformed.new(inner, art.matrix)
      when Styled
        return art unless Style.plain?(art.style)

        inner = thin(art.art, sight, m)
        inner.equal?(art.art) ? art : Styled.new(inner, art.style)
      else art
      end
    end

    # Can a picture with this +box+ show through the window (a Sight)? Asked
    # generously: the box is grown by half its size. Through the wide window
    # words also show where only their letters may reach.
    def seen?(box, sight)
      return false unless box
      return true if meet?(box.grow([box.width, box.height].max * 0.5), sight.corners)

      sight.wide && box.words ? meet?(room(box.whole, true), sight.wide.corners) : false
    end

    # Does the box +b+ meet the convex window with these +corners+? They are
    # apart when one side of the box, or one straight edge of the window, has
    # the other wholly beyond it.
    def meet?(b, corners)
      return false if corners.all? { |x, _| x < b.x0 } || corners.all? { |x, _| x > b.x1 } ||
                      corners.all? { |_, y| y < b.y0 } || corners.all? { |_, y| y > b.y1 }

      points = [[b.x0, b.y0], [b.x1, b.y0], [b.x1, b.y1], [b.x0, b.y1]]
      cx = corners.sum(&:first) / corners.size
      cy = corners.sum(&:last) / corners.size
      corners.each_with_index.none? do |(ax, ay), i|
        bx, by = corners[(i + 1) % corners.size]
        inner = (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
        points.all? { |x, y| ((bx - ax) * (y - ay) - (by - ay) * (x - ax)) * inner < 0 }
      end
    end

    # Is there a reacting part anywhere in +node+? (A shared picture is
    # asked once: every slice of a kaleidoscope inside has it.)
    def reacting?(node)
      case node
      when Reaction then true
      when Many then node.layers.any? { reacting?(_1) } || reacting?(node.style[:effects]&.[](:clip))
      when Transformed then reacting?(node.art)
      when Shared then Memo.recall(:reacting, node) { reacting?(node.art) }
      when Room then reacting?(node.art)
      when Styled then reacting?(node.art) || reacting?(node.style[:effects]&.[](:clip))
      when Clock::React then true
      when Clock::Word, Clock::Later then reacting?(node.child)
      when Clock::Frames then !node.child.nil? && reacting?(node.child)
      else false
      end
    end

    # The matrix as a key for Shared#box: its numbers to 9 decimals, so
    # products of the same turns and mirror images that differ only in
    # rounding (1e-15) are one key.
    def key(m) = [m.a.round(9), m.b.round(9), m.c.round(9), m.d.round(9), m.e.round(9), m.f.round(9)]

    # The picture's box, a little grown so nothing at its edge is cut. For
    # mirror: false it is made even on both sides of straight up, so both
    # straight edges of the window reach as far (each seam joins the two).
    def room(box, mirror)
      room = box.grow([box.width, box.height].max * 0.05 + 1)
      return room if mirror

      x = [room.x0.abs, room.x1.abs].max
      Box.new(-x, room.y0, x, room.y1)
    end

    # The corners of what of +room+ lies in the wedge from +from+ to +to+
    # degrees (clockwise from straight up, with its point on the origin).
    # Empty when the room misses the wedge.
    def window(room, from, to)
      corners = [[room.x0, room.y0], [room.x1, room.y0], [room.x1, room.y1], [room.x0, room.y1]]
      [Geometry.polar(1.0, from - 90), Geometry.polar(1.0, to + 90)].reduce(corners) do |polygon, (nx, ny)|
        keep(polygon, nx, ny, 0.0)
      end
    end

    # The window of slice +k+ where the slice lies: its corners moved by
    # +m+, except the ones on a straight edge, which are put on their seam
    # by the seam's angle and their distance along it (the near or far end
    # of the room on that line). Both slices that meet at a seam work these
    # out from the same two numbers, so they share the edge exactly.
    def placed(corners, m, k, room:, count:, width:, first:, mirror:)
      from = Geometry.polar(1.0, first)
      to = Geometry.polar(1.0, first + width)
      ends_to = along(room, first + width)
      ends_from = mirror ? along(room, first) : ends_to # mirror: false is even both sides
      # The seams the window's two straight edges go to: a mirrored slice
      # has them the other way round.
      seam_from, seam_to = mirror && k.odd? ? [k + 1, k] : [k, k + 1]
      angle = ->(seam) { first + (seam % count) * width }
      points = corners.map do |p|
        if ends_from && on?(p, from) then Geometry.polar(nearest(p, ends_from), angle.(seam_from))
        elsif ends_to && on?(p, to) then Geometry.polar(nearest(p, ends_to), angle.(seam_to))
        else m.apply(*p)
        end
      end
      points.chunk_while { _1 == _2 }.map(&:first).then { |list| list.size > 1 && list.first == list.last ? list[0...-1] : list }
    end

    # Is the point +p+ on the ray from the origin in direction +u+?
    def on?(p, u)
      size = [Math.hypot(*p), 1.0].max
      (u[0] * p[1] - u[1] * p[0]).abs <= 1e-9 * size && u[0] * p[0] + u[1] * p[1] >= -1e-9 * size
    end

    # Of the two ends [near, far], the one at the distance of point +p+.
    def nearest(p, ends)
      t = Math.hypot(*p)
      (t - ends[0]).abs <= (t - ends[1]).abs ? ends[0] : ends[1]
    end

    # [near, far]: where the ray from the origin at +degrees+ runs inside
    # +room+ (nil when it misses).
    def along(room, degrees)
      ends = [0.0, Float::INFINITY]
      Geometry.polar(1.0, degrees).zip([[room.x0, room.x1], [room.y0, room.y1]]).each do |u, (low, high)|
        if u.zero?
          return nil unless low <= 0 && high >= 0
        else
          a, b = [low / u, high / u].minmax
          ends = [[ends[0], a].max, [ends[1], b].min]
        end
      end
      ends[0] <= ends[1] ? ends : nil
    end

    # The part of a convex +polygon+ where nx * x + ny * y <= c.
    def keep(polygon, nx, ny, c)
      polygon.each_with_index.with_object([]) do |(p, i), kept|
        q = polygon[(i + 1) % polygon.size]
        dp = nx * p[0] + ny * p[1] - c
        dq = nx * q[0] + ny * q[1] - c
        kept << p if dp <= 0
        kept << [p[0] + (q[0] - p[0]) * dp / (dp - dq), p[1] + (q[1] - p[1]) * dp / (dp - dq)] if dp * dq < 0
      end
    end

    # Where each slice goes, clockwise from the top. With +mirror+ every
    # other slice is the mirror image, turned to lie against the one before
    # it: each seam is then a mirror line, and the picture flows across it.
    def places(slices, mirror)
      return Array.new(slices) { |k| Affine.rotate(k * 360.0 / slices) } unless mirror

      span = 180.0 / slices
      flip = Affine.scale(-1.0, 1.0)
      Array.new(slices * 2) { |k| k.even? ? Affine.rotate(k * span) : Affine.rotate((k + 1) * span) * flip }
    end
  end
end

module Asobi
  # How Ruby's own objects become pictures (DESIGN §7). This lives here,
  # not in core_ext, so that require "asobi/pure" can do Asobi.art(8)
  # without touching Integer.
  module Convert
    GAP = 4

    module_function

    # Ask +thing+ for its picture: by the rules below when it is one of
    # Ruby's own kinds, else by its own to_art, and so on with what that
    # answers, until the block says it is one. On the way it is on the
    # trail (Cycle), so a thing that holds itself gets the mark there.
    def follow(thing, as)
      asked = nil
      object = thing
      16.times do
        return object if yield(object)

        built_in = call(object, as)
        return built_in if built_in
        raise Messages.error(TypeError, :not_art, thing: Asobi.send(:describe, thing)) unless object.respond_to?(:to_art)

        unless asked&.any? { _1.equal?(object) } # (a to_art that answers self goes on to the error below)
          return Cycle::MARK if Cycle.inside?(object)

          Cycle.enter(object)
          (asked ||= []) << object
        end
        object = object.to_art
      end
      raise Messages.error(TypeError, :to_art_loop, thing: Asobi.send(:describe, thing))
    ensure
      asked&.each { Cycle.leave(_1) }
    end

    # A picture, or nil when +object+ is not one of Ruby's own kinds.
    def call(object, as)
      case object
      when nil then Asobi.nothing
      when Numeric then object.real? ? number(object, as) : nil
      when String then Asobi.text(object)
      when Symbol then Asobi.text(object.to_s)
      when Range then sequence(range_items(object), as)
      when Array then Cycle.once(object) { sequence(object, as) }
      when Hash then Cycle.once(object) { table(object, as) }
      when Cell then object.picture(as)
      end
    end

    # A cell of a table that could lead back to its row. It becomes a
    # picture with the row on the trail (Cycle): the row itself is never
    # asked, only its cells.
    Cell = Data.define(:row, :thing) do
      def self.of(row, thing)
        case thing
        when Node, Numeric, String, Symbol, nil then thing # these lead nowhere
        else new(row, thing)
        end
      end

      def picture(as)
        Cycle.once(row) { defined?(Motion) ? Motion.reach(thing, as:) : Asobi.art(thing, as:) }
      end
    end

    # A size: a disc of that radius, or +as+ resized so that half of its
    # larger side is that size. Negative: the same, as a line only.
    def number(n, as)
      Check.number(n, word: :to_art, name: :number, example: "8.to_art")
      return Asobi.nothing if n.zero?

      size = n.abs.to_f
      picture =
        if as.nil?
          Asobi.circle(radius: size)
        else
          shape = Asobi.art(as)
          box = shape.box(IDENTITY)
          half = box && [box.width, box.height].max / 2.0
          half && half.positive? ? shape.scale(size / half) : shape
        end
      n.negative? ? picture.outlined : picture
    end

    # A list, a range or a Hash laid out with +gap+ and +align+ (both
    # given or not, as to_art(gap:, align:) has them: see core_ext), in
    # in_row's meaning: +gap+ between the pictures (between the columns
    # and between the rows of a table), +align+ where they meet across a
    # row (:top, :center, :bottom; the cells of a table across their row).
    # They lay out this list only: a list inside it, a cell of a table,
    # is a picture by the plain rules.
    def laid_out(object, as, gap: nil, align: nil)
      example = "[circle, square].to_art(gap: 10, align: :bottom)"
      gap = GAP if gap.nil?
      gap = Check.number(gap, word: :to_art, name: :gap, example:) unless Value.number?(gap)
      side = align.nil? ? :center : Anchor.align(align, word: :to_art, along: :row, example:)
      if defined?(Motion) && as.is_a?(Motion) # its shape at each moment, so the trail starts here each time
        return Motion.combine([as]) { |(shape)| laid_out(object, shape, gap:, align:) }
      end

      Cycle.once(object) do
        case object
        when Hash then table(object, as, gap, side)
        when Range then sequence(range_items(object), as, gap, side)
        else sequence(object.to_a, as, gap, side)
        end
      end
    end

    # Side by side with a small gap. A list with lists in it is a table
    # (see grid). A list that leads back to this one is not laid out again:
    # it is one picture, the mark.
    def sequence(items, as, gap = GAP, align = :center)
      if items.any?(Array)
        items = items.map { _1.is_a?(Array) && Cycle.inside?(_1) ? Cycle::MARK : _1 }
        return grid(items, as, gap, align) if items.any?(Array)
      end

      Asobi.gather(items, as:) { |arts| Many.new(arts).in_row(gap:, align:) }
    end

    # A list of lists is a table: each inner list is a row, each thing in
    # it a cell, and the cells sit in the middle of their place (a cell that
    # is itself a list becomes a picture by these same rules: a row, or a
    # small table). Something in the list that is not a list is a row of
    # its own, centred across the table. The answer is a Many of rows, each
    # a Many of its cells, so colours given to it go row by row.
    def grid(items, as, gap = GAP, align = :center)
      counts = items.map { _1.is_a?(Array) ? _1.size : nil }
      cells = items.flat_map { |row| row.is_a?(Array) ? row.map { Cell.of(row, _1) } : [row] }
      Asobi.gather(cells, as:) do |arts|
        at = 0
        rows = counts.map do |n|
          row = n ? arts[at, n] : arts[at]
          at += n || 1
          row
        end
        lay_out(rows, [:center], gap, align)
      end
    end

    # One row per pair: the keys in one column, each flush right against
    # its value, and the values in the next, flush left.
    def table(hash, as, gap = GAP, align = :center)
      Asobi.gather(hash.to_a.flatten(1), as:) { |arts| lay_out(arts.each_slice(2).to_a, %i[right left], gap, align) }
    end

    # Rows of cells set as a table: +rows+ holds, for each row, a list of
    # its cell pictures, or one picture that is a row of its own. Every
    # column is as wide as its widest cell and every row as tall as its
    # tallest, +gap+ apart, and the whole table is centred on the origin.
    # +aligns+ says, column by column, where a cell sits across its column:
    # :left, :center or :right (the last one goes on for further columns).
    # +align+ says where a cell sits across its row: in the middle, or at
    # the row's :top or :bottom. A column or row with nothing to measure
    # takes no room, as in in_row.
    def lay_out(rows, aligns, gap = GAP, align = :center)
      return ValuePart.table(rows, aligns, gap, align) if gap.is_a?(Value)

      rows = flush(rows, aligns, align)
      boxes = rows.map { |row| row.is_a?(Array) ? row.map { _1.box(IDENTITY) } : row.box(IDENTITY) }
      widths = []
      boxes.each do |row|
        next unless row.is_a?(Array)

        row.each_with_index { |b, j| widths[j] = [widths[j] || 0.0, b.width].max if b }
      end
      heights = boxes.map { |row| row.is_a?(Array) ? row.compact.map(&:height).max : row&.height }
      lefts = starts(widths, gap)
      tops = starts(heights, gap)
      placed = rows.each_with_index.map do |row, i|
        b = boxes[i]
        next row.is_a?(Array) ? Many.new(row) : row unless heights[i]

        middle = tops[i] + heights[i] / 2.0
        next row.move(right: -b.cx, down: middle - b.cy) unless row.is_a?(Array)

        cells = row.each_with_index.map do |cell, j|
          next cell unless (c = b[j])

          left = lefts[j]
          right =
            case aligns[j] || aligns.last
            when :left then left - c.x0
            when :right then left + widths[j] - c.x1
            else left + widths[j] / 2.0 - c.cx
            end
          down =
            case align
            when :top then tops[i] - c.y0
            when :bottom then tops[i] + heights[i] - c.y1
            else middle - c.cy
            end
          cell.move(right:, down:)
        end
        Many.new(cells)
      end
      Many.new(placed)
    end

    # Words in a cell keep to the side their column lines up by, so a
    # column flush left or right is exact (see Text.flush); across their
    # row they keep to the side the cells meet by (+align+), the middle
    # unless said.
    def flush(rows, aligns, align = :center)
      rows.map do |row|
        next Text.flush(row, x: :center, y: :center) unless row.is_a?(Array)

        row.each_with_index.map { |cell, j| Text.flush(cell, x: aligns[j] || aligns.last, y: align) }
      end
    end

    # Where each of these sizes starts when they are laid end to end, +gap+
    # apart and centred on 0 (nil for a size that is nil: it takes no room).
    def starts(sizes, gap = GAP)
      at = 0.0
      ends = []
      found = sizes.map do |size|
        next nil unless size

        start = at
        at += size + gap
        ends << at - gap
        start
      end
      half = (found.compact.min.to_f + ends.max.to_f) / 2.0 # (with a gap below 0 the last one may not be the farthest)
      found.map { _1 && _1 - half }
    end

    # The things in a range, as a list. A range is short to write however
    # long it is, so it is not made into a list to see whether it is too
    # long: whole numbers are counted, and of others (letters, dates) no
    # more are taken than one too many.
    def range_items(range)
      if range.end.nil? || range.begin.nil? || (range.end.is_a?(Float) && range.end.infinite?)
        raise Messages.error(ArgumentError, :endless, got: range.inspect)
      end

      most = Check::MOST_PICTURES
      counted = range.begin.is_a?(Integer) && Check.plain?(range.end)
      items = range.first(most + 1) unless counted && range.size > most
      return items if items && items.size <= most

      raise Messages.error(ArgumentError, :long_range, most: Check.commas(most), got: range.inspect)
    rescue TypeError
      raise Messages.error(ArgumentError, :endless, got: range.inspect)
    end
  end
end

Asobi::Messages.add(:bad_blend,
                    en: "blended can mix in these ways: %{modes}, like blended(:screen). You gave %{got}.",
                    ja: "blended の混ざり方は %{modes} から選んでください（いまは %{got}）。例：blended(:screen)")
Asobi::Messages.add(:bad_all,
                    en: "all: on %{word} can be true or false (true paints the pictures inside a group too), like %{example}. You gave %{got}.",
                    ja: "%{word} の all: には true か false を渡してください（いまは %{got}）。true にするとグループの中の絵も塗り直します。例：%{example}")
Asobi::Messages.add(:bad_anchor,
                    en: "%{word} needs %{name}: to be a point of the picture (%{names}) or [x, y], like %{example}. You gave %{got}%{hint}.",
                    ja: "%{word} の %{name}: には絵の点（%{names}）か [x, y] を渡してください（いまは %{got}）%{hint}。例：%{example}")
Asobi::Messages.add(:bad_align,
                    en: "%{word} can line pictures up by %{names}, like %{example}. You gave %{got}%{hint}.",
                    ja: "%{word} の align: には %{names} のどれかを渡してください（いまは %{got}）%{hint}。例：%{example}")
Asobi::Messages.add(:align_in_a_row,
                    en: "%{word} puts pictures side by side, so align: can be %{names}, like %{example}. You gave %{got}, which is for pictures stacked top to bottom (in_column, above).",
                    ja: "%{word} は横に並べる言葉なので、align: には %{names} のどれかを渡してください（いまは %{got}。%{got} は縦に積むとき（in_column、above）に使います）。例：%{example}")
Asobi::Messages.add(:align_in_a_column,
                    en: "%{word} stacks pictures top to bottom, so align: can be %{names}, like %{example}. You gave %{got}, which is for pictures side by side (in_row, beside).",
                    ja: "%{word} は縦に積む言葉なので、align: には %{names} のどれかを渡してください（いまは %{got}。%{got} は横に並べるとき（in_row、beside）に使います）。例：%{example}")
Asobi::Messages.add(:bad_mirror,
                    en: "kaleidoscope's mirror: can be true or false (true lays each slice next to its mirror image), like kaleidoscope(6, mirror: false). You gave %{got}.",
                    ja: "kaleidoscope の mirror: には true か false を渡してください（いまは %{got}）。true にすると、切り取った1切れの隣にその鏡像を並べます。例：kaleidoscope(6, mirror: false)")
