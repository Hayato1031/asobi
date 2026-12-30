# frozen_string_literal: true

module Asobi
  # Several pictures that are, together, one picture.
  #
  # It is Enumerable, so everything you know about collections applies
  # (each, select, each_slice, zip, count ...), and it is a picture, so
  # every word in Asobi::Art applies too.
  #
  # Moving, turning or resizing a Many does the same to each of its
  # pictures, so the answer is still a Many you can arrange. Colours given
  # to the whole Many are kept on the group (+style+), and do not override
  # colours given to the pictures inside it (see Asobi::Drawing), unless
  # you write all: true, as in colored(:navy, all: true) (see Asobi.paint_all).
  Many = Data.define(:items, :style) do
    include Enumerable
    include Art
    include Node
    undef_method :with

    alias_method :keep, :initialize # Data's own, which keeps what it is given

    def initialize(items:, style: {})
      pictures = items.instance_of?(Array) && items.all?(Asobi::Node) ? items.dup : items.map { Asobi.art(_1) }
      made(pictures.freeze, Asobi::Style.clean(style), Asobi::Many.depth(pictures))
    end

    # Many.new for a frozen Array of pictures and a style that is clean and
    # frozen already (that of another picture, or none).
    def self.made(items, style = Asobi::Style::NONE, nesting = depth(items))
      allocate.__send__(:made, items, style, nesting)
    end

    def made(items, style, nesting)
      @nesting = nesting if nesting.positive?
      keep(items:, style:)
      self
    end
    private :made

    # As Styled's: which effect comes first shows.
    def ==(other) = super && Asobi::Effects.same_order?(style[:effects], other.style[:effects])
    def eql?(other) = super && Asobi::Effects.same_order?(style[:effects], other.style[:effects])

    # --- groups in groups --------------------------------------------------
    # a + b + c is a group in a group, ((a, b), c), so dots.reduce(:+) is
    # nested as deep as there are dots. A walk that calls itself for each
    # group in a group takes that much of Ruby's stack, and the playground's
    # Ruby (ruby.wasm) stops for good at about 30. So the walks go through a
    # deep group with the words below, which use a list and not the stack.
    # The picture stays nested as it was written, and so does its SVG.

    # How many plain groups lie one inside the other in this group. It is
    # counted once, when the group is made, from the groups directly in it.
    def nesting = @nesting || 0

    def self.depth(items)
      return 0 unless items.any?(Asobi::Many)

      deepest = 0
      items.each do |art|
        deepest = art.nesting + 1 if art.is_a?(Asobi::Many) && art.nesting >= deepest && art.style.empty?
      end
      deepest
    end

    # Nested too deep for a walk that calls itself?
    def deep? = nesting > Asobi::Many::DEEP

    # A plain group: a Many without a style, as + makes.
    def self.plain?(art) = art.is_a?(Asobi::Many) && art.style.empty?

    # The pictures of this group, for a question about all of them (any?,
    # the box around them): its items, or in a deep group the pictures of
    # the plain groups inside too (of a group met twice, once).
    def layers
      return items unless deep?

      found = []
      Asobi::Many.inside_out(items) { found << _1 unless Asobi::Many.plain?(_1) }
      found
    end

    # The items with each picture changed by the block. In a deep group the
    # block gets the pictures of the plain groups inside, and the groups
    # stay as they are nested (the same group when nothing in it changed).
    def change_items(&change)
      return items.map(&change) unless deep?

      groups = {}.compare_by_identity
      changed = ->(arts) { arts.map { Asobi::Many.plain?(_1) ? groups[_1] : change.call(_1) } }
      Asobi::Many.inside_out(items) do |group|
        next unless Asobi::Many.plain?(group)

        inside = changed.call(group.items)
        same = inside.each_with_index.all? { |art, i| art.equal?(group.items[i]) }
        groups[group] = same ? group : Asobi::Many.made(inside.freeze)
      end
      changed.call(items)
    end

    # The pictures in +arts+ and in the plain groups there, one by one, from
    # the inside out: a group comes after everything in it, and only once.
    # A group that is a key of +known+ is left out, with all that is in it.
    def self.inside_out(arts, known = {})
      met = {}.compare_by_identity
      open = [[nil, arts, 0]] # the groups we are in: [group, its pictures, which one is next]
      until open.empty?
        group, inside, i = here = open.last
        if i == inside.size
          open.pop
          yield group if group
          next
        end
        here[2] = i + 1
        art = inside[i]
        if !plain?(art) then yield art
        elsif !met[art] && !known.key?(art)
          met[art] = true
          open << [art, art.items, 0]
        end
      end
    end

    # The same pictures in the order they are drawn, without the groups, and
    # each as often as it is there. A kaleidoscope stays one group: its
    # slices are drawn added up, which only the whole group can say
    # (Drawing.slices?).
    def self.each_layer(arts, &)
      return arts.each(&) if arts.none? { plain?(_1) }

      open = [[arts, 0]]
      until open.empty?
        inside, i = here = open.last
        next open.pop if i == inside.size

        here[1] = i + 1
        art = inside[i]
        plain?(art) && !Asobi::Drawing.slices?(art.items) ? open << [art.items, 0] : yield(art)
      end
    end

    # A Many as it is; any other picture as a group of one. A moving part
    # (Asobi::Room) is its group at this moment (see Room#many). +by_room+: for
    # a word that puts each picture by its room (Value.by_room). Done to the
    # whole group here, that is there once, and not again in every picture.
    def self.of(art, by_room = false)
      return art if art.is_a?(Asobi::Many)
      return art.many(by_room) if art.is_a?(Asobi::Room)

      Asobi::Value.group(by_room ? Asobi::Value.by_room(art) : art) || new([art])
    end

    def each(&) = items.each(&)
    def size = items.size
    def empty? = items.empty?

    # --- picking -----------------------------------------------------------
    # Some of the pictures of a Many are a Many again: the same style (a
    # colour or an effect given to the whole group), each picture where it
    # stands. So a part of a group is still a picture you can go on with:
    #
    #   dots.take(5).colored(:gold)
    #   dots[0..3].pulse
    #   ring.select.with_index { |_, i| i.even? }.spin
    #
    # One picture (many[0], first, last) is that picture. Everything else
    # Enumerable answers (map, sort_by, each_slice, find_all ...) is as Ruby
    # has it, as with a Hash, whose select is a Hash but find_all an Array.

    # many[0] is one picture (nil when there is none); many[1..3] and
    # many[1, 3] are a Many (an empty one when there is nothing there).
    def [](*where)
      found = items[*where]
      return pick(found) if found.is_a?(Array)
      return pick([]) if found.nil? && (where.size > 1 || !where.first.respond_to?(:to_int))

      found
    end
    alias_method :slice, :[]

    def first(*count) = count.empty? ? items.first : pick(items.first(how_many(:first, count.first)))
    def last(*count) = count.empty? ? items.last : pick(items.last(how_many(:last, count.first)))
    def take(count) = pick(items.take(how_many(:take, count)))
    def drop(count) = pick(items.drop(how_many(:drop, count)))

    # Without a block, an Enumerator whose answer is still a Many:
    #   grid.select.with_index { |_, i| i.even? }
    def select(&block)
      return enum_for(:select) { size } unless block

      pick(items.select(&block))
    end
    alias_method :filter, :select

    def reject(&block)
      return enum_for(:reject) { size } unless block

      pick(items.reject(&block))
    end

    def box(m)
      Asobi::Effects.grow(Asobi::Style.around(layers, style, m), style[:effects], m)
    end

    # --- arranging ---------------------------------------------------------
    # Each answers a new Many with the same pictures in new places.

    # Left to right, touching (or +gap+ apart), centred on the origin.
    # align: :top or :bottom lines their tops or bottoms up instead of
    # their middles (bars.in_row(gap: 4, align: :bottom) is a bar chart).
    def in_row(gap_ = nil, gap: gap_ || 0, align: :center)
      return Asobi::Value.part(self, :in_row, gap, align:) if gap.is_a?(Asobi::Value)

      Asobi::Check.number(gap, word: :in_row, name: :gap, example: "in_row(gap: 4)")
      side = Asobi::Anchor.align(align, word: :in_row, along: :row, example: "in_row(gap: 4, align: :bottom)")
      line_up(gap.to_f, :x, side)
    end

    # Top to bottom. align: :left or :right lines up their left or right
    # edges instead of their middles.
    def in_column(gap_ = nil, gap: gap_ || 0, align: :center)
      return Asobi::Value.part(self, :in_column, gap, align:) if gap.is_a?(Asobi::Value)

      Asobi::Check.number(gap, word: :in_column, name: :gap, example: "in_column(gap: 4)")
      side = Asobi::Anchor.align(align, word: :in_column, along: :column, example: "in_column(gap: 4, align: :left)")
      line_up(gap.to_f, :y, side)
    end

    # A table, filled row by row. Every cell is as big as the biggest
    # picture. Without columns:, the table is about as wide as it is tall.
    def in_grid(columns_ = nil, columns: columns_, gap: 0)
      columns ||= [Math.sqrt(size).ceil, 1].max
      columns = Asobi::Check.whole(columns, word: :in_grid, name: :columns, example: "in_grid(columns: 3)", min: 1)
      return Asobi::Value.part(self, :in_grid, columns, gap:) if gap.is_a?(Asobi::Value)

      Asobi::Check.number(gap, word: :in_grid, name: :gap, example: "in_grid(columns: 3, gap: 4)")
      pictures = items.map { Asobi::Value.by_room(_1) }
      boxes = pictures.map { _1.box(IDENTITY) }
      found = boxes.compact
      cell_w = found.map(&:width).max.to_f + gap
      cell_h = found.map(&:height).max.to_f + gap
      used = [columns, size].min
      rows = (size / columns.to_f).ceil
      place do |_art, _t, i|
        art = pictures[i]
        b = boxes[i]
        x = (i % columns - (used - 1) / 2.0) * cell_w
        y = (i / columns - (rows - 1) / 2.0) * cell_h
        b ? art.move(right: x - b.cx, down: y - b.cy) : art
      end
    end

    # Evenly around a circle, clockwise from the top. Without radius:, the
    # circle is just big enough that neighbours do not touch. With
    # facing_out: true each picture turns so its top points outwards.
    def in_ring(radius_ = nil, radius: radius_, facing_out: false)
      radius ||= auto_ring_radius
      return Asobi::Value.part(self, :in_ring, radius, facing_out:) if radius.is_a?(Asobi::Value)

      Asobi::Check.number(radius, word: :in_ring, name: :radius, example: "in_ring(radius: 60)", min: 0)
      place do |art, t|
        angle = t * 360
        art = home(art)
        art = art.rotate(angle) if facing_out
        x, y = Asobi::Geometry.polar(radius, angle)
        art.move(right: x, down: y)
      end
    end

    # Turn each picture a little more than the last, around the centre.
    # (Move a petal off-centre, repeat it, fan it: a flower.) A fan of less
    # than a full turn is spread evenly and centred on straight up.
    def in_fan(over_ = nil, over: over_ || 360)
      return Asobi::Value.part(self, :in_fan, over) if over.is_a?(Asobi::Value)

      Asobi::Check.number(over, word: :in_fan, name: :over, example: "in_fan(over: 180)")
      return self if empty?

      if over.abs >= 360 || size == 1
        place { |art, t| art.rotate(t * over) }
      else
        step = over.to_f / (size - 1)
        place { |art, _t, i| art.rotate(i * step - over / 2.0) }
      end
    end

    # A sunflower-seed spiral from the centre outwards. Without spacing:,
    # it is the size of the biggest picture: the closest neighbours (at the
    # centre) then just touch, and those further out have room to spare.
    def in_spiral(spacing_ = nil, spacing: spacing_)
      spacing ||= biggest_size
      return Asobi::Value.part(self, :in_spiral, spacing) if spacing.is_a?(Asobi::Value)

      Asobi::Check.number(spacing, word: :in_spiral, name: :spacing, example: "in_spiral(spacing: 8)", min: 0)
      golden = 180 * (3 - Math.sqrt(5)) # the golden angle, in degrees
      place do |art, _t, i|
        x, y = Asobi::Geometry.polar(spacing * Math.sqrt(i), i * golden)
        home(art).move(right: x, down: y)
      end
    end

    # Random places inside an area centred on the origin.
    #
    #   scattered                     an area chosen from count and size
    #   scattered(over: 200)          a 200 x 200 square
    #   scattered(over: [300, 100])   300 wide, 100 tall
    #   scattered(seed: 7)            the same picture every time, everywhere
    #
    # Without seed:, each run differs, but a run stays the same when the
    # live view evaluates the sketch again (see Asobi::Random).
    def scattered(over_ = nil, over: over_, seed: nil)
      if Asobi::Value.any?(over) # (every place of the value has the same random places)
        return Asobi::Value.part(self, :scattered, over, seed: seed.nil? ? Asobi::Random.next_seed : seed)
      end

      w, h = scatter_area(over)
      random = Asobi::Random.generator(seed)
      place do |art|
        home(art).move(right: (random.rand - 0.5) * w, down: (random.rand - 0.5) * h)
      end
    end

    # Change each picture where it stands. The block gets the picture, then
    # t (0.0 for the first, approaching 1.0 for the last), then its number.
    #
    #   dot.repeat(12).in_ring.change_each { |one, t| one.scale(1 + t) }
    def change_each(&block)
      unless block
        raise Asobi::Messages.error(ArgumentError, :need_block, word: :change_each,
                                    example: "change_each { |one, t, i| one.rotate(t * 90) }")
      end

      results = items.each_with_index.map { |art, i| block.call(art, i.fdiv(size), i) }
      kept = style
      Asobi.gather(results) { |arts| Asobi::Many.new(arts, kept) }
    end

    private

    # Every picture in a new place: the block gets it, how far along it is
    # (0.0 for the first, approaching 1.0) and its number.
    def place
      count = items.size
      Asobi::Many.made(Array.new(count) { |i| yield items[i], i.fdiv(count), i }.freeze, style)
    end

    # A count for take, drop, first, last: a whole number, 0 or more.
    def how_many(word, count)
      Asobi::Check.whole(count, word:, name: :count, example: "dots.#{word}(3)")
    end

    # Some of the pictures, as a Many with this one's style.
    def pick(chosen) = Asobi::Many.made(chosen.freeze, style)

    # One after another along +axis+ (:x for a row, :y for a column), the
    # whole line centred on the origin. Across the line the pictures meet
    # at +side+: their middles (:center), or their tops, bottoms, left or
    # right edges, which then lie on one line through the edge of the
    # biggest picture, so the line stays centred both ways. Words are made
    # flush with that side of their box (see Asobi::Text.flush): their box
    # is an estimate, but the side they keep to is exact, so lines of words
    # really do line up.
    def line_up(gap, axis, side = :center)
      flushed = items.map do |item|
        art = Asobi::Value.by_room(item)
        axis == :x ? Asobi::Text.flush(art, y: side) : Asobi::Text.flush(art, x: side)
      end
      boxes = flushed.map { _1.box(IDENTITY) }
      across = side == :center ? 0.0 : boxes.compact.map { axis == :x ? _1.height : _1.width }.max.to_f / 2.0
      cursor = 0.0
      starts = ends = nil # the line, from its first edge to its last
      placed = flushed.each_with_index.map do |art, i|
        b = boxes[i]
        next [art, false] unless b

        moved =
          if axis == :x
            art.move(right: cursor - b.x0, down: side == :center ? -b.cy : edge(b, side, across))
          else
            art.move(right: side == :center ? -b.cx : edge(b, side, across), down: cursor - b.y0)
          end
        starts = [starts, cursor].compact.min # (with a gap below 0 the next picture may start before this one)
        cursor += (axis == :x ? b.width : b.height) + gap
        ends = [ends, cursor - gap].compact.max
        [moved, true]
      end
      half = (starts.to_f + ends.to_f) / 2.0
      shifted = placed.map do |art, measured|
        next art unless measured

        axis == :x ? art.move(left: half) : art.move(up: half)
      end
      Asobi::Many.made(shifted.freeze, style)
    end

    # How far to move a picture with box +b+ across the line so that its
    # +side+ lies +half+ away from the middle of the line.
    def edge(b, side, half)
      case side
      when :top then -half - b.y0
      when :bottom then half - b.y1
      when :left then -half - b.x0
      else half - b.x1 # :right
      end
    end

    # Arranging starts from scratch. Each picture is first brought home, the
    # middle of its box onto the origin, so that arranging a group that was
    # already arranged (a row made by to_art, say) gives the new arrangement
    # and not a mix of the two.
    def home(art)
      art = Asobi::Value.by_room(art)
      b = art.box(IDENTITY)
      return art unless b && (b.cx.abs > 1e-9 || b.cy.abs > 1e-9)

      art.move(left: b.cx, up: b.cy)
    end

    # How far a picture reaches from the origin, at most (its box corners).
    def reach(art)
      b = art.box(IDENTITY)
      return 0.0 unless b

      [[b.x0, b.y0], [b.x1, b.y0], [b.x0, b.y1], [b.x1, b.y1]].map { |x, y| Math.hypot(x, y) }.max
    end

    # Neighbours sit 2 * sin(180 / n) * radius apart; make that a little
    # more than the widest picture's reach on both sides.
    def auto_ring_radius
      r = items.map { reach(home(_1)) }.max.to_f
      return 0.0 if r.zero?
      return r * 1.1 if size <= 2

      [(2.2 * r) / (2 * Math.sin(Math::PI / size)), r * 1.1].max
    end

    def biggest_size
      sizes = items.filter_map { _1.box(IDENTITY) }.map { [_1.width, _1.height].max }
      sizes.max || 10.0
    end

    def scatter_area(over)
      if over.nil?
        side = biggest_size * 2 * Math.sqrt([size, 1].max)
        return [side, side]
      end

      w, h = over.is_a?(Array) ? over : [over, over]
      ok = (over.is_a?(Array) ? over.size == 2 : true) && [w, h].all? { Asobi::Check.number?(_1) && _1 >= 0 }
      raise Asobi::Messages.error(ArgumentError, :bad_area, got: Asobi::Check.shown(over)) unless ok

      [w.to_f, h.to_f]
    end
  end

  class Many
    DEEP = 8 # plain groups one inside the other that a walk may still call itself for (see deep?)
  end
end
