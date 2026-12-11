# frozen_string_literal: true

module Asobi
  # A moving part inside a picture put together (DESIGN.md section 16, D11).
  #
  # Motion.combine hands its block a Room for every moving part, instead of
  # the part's picture at that moment. A Room is a picture like any other
  # (every word works on it), with one difference: its box is always the
  # part's room, the place the part takes over its whole loop. So whatever
  # the block does with it (in_row, beside, rotate(around: :center), a
  # gradient over it) comes out the same at every moment, and the same in
  # every renderer: the browser gets the same room in the reel.
  #
  #   part  the moving part: an Asobi::Motion (a motion word, frames, a
  #         trail, a reaction), or a Room::Piece (one item of a part split
  #         by Many.of, see Room#many)
  #   art   the part's picture at this moment, with every word the block
  #         used on the Room already applied, exactly as 0.3 applied it
  #   place which room of the part it takes (see Room#room)
  #   widen how much a line put on it from outside grows the room
  #   ops   the words used on the Room, oldest first (see below)
  #
  # Motion#at(t) gives the block Rooms and, at the end, puts each Room's
  # art in its place (Room.resolve): the picture is exactly 0.3's, except
  # where the block measured the Room (places, name points) or painted it
  # with a gradient (one sheet over the room: see Room#painted).
  #
  # ops, for a canvas build (Asobi::Clock), each an Array:
  #   [:transform, affine]          moved, turned, resized: outside the part
  #   [:affect, key, value]         an effect (glow, blur, shadow, clip,
  #                                 blend): outside, its range is the room
  #   [:paint, colors, all]         colours: one colour goes inside the
  #                                 part, a gradient outside (a sheet over
  #                                 the room), several colours per item
  #   [:restyle, edit]              lines, opacity (edit: a proc on the
  #                                 style Hash, as Asobi.restyle): inside
  #   [:clear, color]               cleared by colored(all: true): inside
  #   [:flush, x, y]                words flushed (Text.flush): inside
  #   [:thin]                       thinned for a kaleidoscope's slice:
  #                                 only for the picture at one moment
  Room = Data.define(:part, :art, :place, :widen, :ops) do
    include Art
    include Node
    undef_method :with

    def initialize(part:, art:, place: nil, widen: 0.0, ops: Asobi::Room::NO_OPS)
      Thread.current[Asobi::Room::MADE] = Asobi::Room.made + 1
      super
    end

    # The room of the part (a Box, nil when it draws nothing), in the
    # part's own coordinates, grown by any line put on it from outside.
    # +place+ is the room itself (a piece), or which room of the part:
    # nil for its whole loop, :peak for a value's way out (Motion#room).
    def room
      base = place.is_a?(Asobi::Box) || !part.is_a?(Asobi::Motion) ? place : part.room(place)
      base && widen.positive? ? base.grow(widen) : base
    end

    def inspect = "#<Asobi::Room #{part.inspect}#{ops.empty? ? "" : " #{ops.map(&:first).join(" ")}"}>"
    alias_method :to_s, :inspect

    # The room after the words used on it, under +m+: the room's corners
    # moved by every transform, grown by every effect.
    def box(m) = outside(ops.size, m)

    # The room as a rectangle [x0, y0, x1, y1] (a Box), before any word.
    def corners(box) = [[box.x0, box.y0], [box.x1, box.y0], [box.x1, box.y1], [box.x0, box.y1]]

    # --- the building blocks of art.rb, on a Room ---------------------------
    # Each applies the block to the picture at this moment (as 0.3 did) and
    # writes the word down for a canvas build.

    def transformed(matrix)
      return self if matrix.identity?

      grown(Asobi.transform(art, matrix), [:transform, matrix])
    end

    def restyled(&edit)
      probe = edit.call({})
      widen = Asobi::Style.stroked?(probe) ? Asobi::Style.stroke_width(probe) / 2.0 * Asobi::Room.scale_of(part) : 0.0
      grown(Asobi.restyle(art, &edit), [:restyle, edit], widen:)
    end

    # A gradient is one sheet spread over the room (DESIGN: "ほかに場所を
    # 使う決まり"): the group of this moment (or the picture as a group of
    # one) takes the gradient, and +spread+ says the room it covers, so it
    # neither moves nor stretches while the part plays. One colour, or
    # several, are painted as 0.3 painted them.
    def painted(colors, all)
      # One gradient over the whole part: one sheet spread over its room
      # (the look's sheet), the same at every moment. Several colours
      # going round the pictures of a group are painted as 0.3 did.
      unless colors.first.is_a?(Gradient) && (colors.size == 1 || !art.is_a?(Many))
        return grown(all ? Asobi.paint_all(art, colors) : Asobi.paint(art, colors), [:paint, colors, all])
      end

      spread = box(IDENTITY)
      group = art.is_a?(Many) ? art : Many.new([art])
      sheet = all ? Asobi.paint_all(group, colors.first(1)) : Asobi.paint(group, colors.first(1))
      sheet = Many.new(sheet.items, sheet.style.merge(spread:)) if spread && !Room.same_box?(spread, natural(group))
      grown(sheet, [:paint, colors, all])
    end

    def cleared(color, seen)
      cleared = Asobi.clear_paint(art, color, seen)
      cleared.equal?(art) ? self : grown(cleared, [:clear, color])
    end

    def affected(key, value) = grown(Asobi.affect(art, key, value), [:affect, key, value])

    def flushed(x: nil, y: nil)
      flushed = Asobi::Text.flush(art, x:, y:)
      flushed.equal?(art) ? self : grown(flushed, [:flush, x, y])
    end

    def thinned(corners, m)
      thin = Asobi::Kaleidoscope.thin(art, corners, m)
      thin.equal?(art) ? self : grown(thin, [:thin])
    end

    # Many.of(room): the group of this moment, its pictures where they are.
    # A part that moves each picture of a group the same way (a motion word
    # on a Many) is split into one Room per picture, each with its own
    # room, so arranging them is the same at every moment (D11). Any other
    # part answers its picture at this moment, as 0.3 did, and a canvas
    # build draws that step as frames (Room.baked!).
    def many
      return Many.new([self]) unless art.is_a?(Many)

      pieces = Asobi::Room.pieces(self)
      return Many.new(pieces, art.style) if pieces

      Asobi::Room.baked!
      art
    end

    # Anything else a picture of this moment answers (items, size, each ...)
    # is its answer: the block looked inside the part, and a canvas build
    # draws that step as frames.
    def method_missing(name, ...)
      return super unless art.respond_to?(name)

      Asobi::Room.baked!
      art.public_send(name, ...)
    end

    def respond_to_missing?(name, include_private = false) = art.respond_to?(name) || super

    private

    # The box a gradient on +group+ spreads over without a spread: its
    # pictures' boxes together (see Drawing.style).
    def natural(group) = Asobi::Box.union(group.items.map { _1.box(IDENTITY) })

    def grown(changed, op, widen: 0.0)
      Asobi::Room.new(part:, art: changed, place:, widen: self.widen + widen, ops: (ops + [op]).freeze)
    end

    def outside(k, m)
      if k.zero?
        return nil unless room
        return room if m.equal?(IDENTITY) || m.identity?

        return Asobi::Box.around(corners(room).map { m.apply(*_1) })
      end
      name, a, b = ops[k - 1]
      case name
      when :transform then outside(k - 1, m * a)
      when :affect then Asobi::Effects.grow(outside(k - 1, m), { a => b }, m)
      else outside(k - 1, m)
      end
    end
  end

  class Room
    MADE = :asobi_rooms_made # Thread.current: how many Rooms were made
    BAKED = :asobi_room_baked # Thread.current: a step that a canvas build draws as frames
    NO_OPS = [].freeze

    # One item of a part split by Room#many: the +index+-th picture of the
    # group +part+ moves (a Motion whose plan is a word on a Many, or a
    # Piece again for a word on a word on a Many).
    Piece = Data.define(:part, :index) do
      def inspect = "#<Asobi::Room::Piece #{index} of #{part.inspect}>"
      alias_method :to_s, :inspect
    end

    @no_room = ObjectSpace::WeakMap.new # pictures known to hold no Room

    class << self
      def made = Thread.current[MADE] || 0

      # The Room of +part+ (a Motion) whose picture now is +art+.
      def make(part, art, place = nil) = new(part:, art:, place:)

      # Note that a step could not be kept as parts (see Room#many).
      def baked! = Thread.current[BAKED] = true

      # Are two boxes (or nils) the same, to 1e-9?
      def same_box?(a, b)
        return a.nil? && b.nil? if a.nil? || b.nil?

        [a.x0 - b.x0, a.y0 - b.y0, a.x1 - b.x1, a.y1 - b.y1].all? { _1.abs < 1e-9 }
      end

      # Run the block, and answer [its answer, whether a step was baked].
      def watching_bakes
        saved = Thread.current[BAKED]
        Thread.current[BAKED] = false
        answer = yield
        [answer, Thread.current[BAKED]]
      ensure
        Thread.current[BAKED] = saved
      end

      # +node+ with every Room replaced by its picture at this moment. What
      # holds no Room is answered as it is; a picture met twice (the one
      # every slice of a kaleidoscope shares) gives one answer.
      def resolve(node, seen = {}.compare_by_identity)
        return node if @no_room[node]

        seen.fetch(node) do
          found = resolve_now(node, seen)
          @no_room[node] = true if found.equal?(node) && !node.is_a?(Room)
          seen[node] = found
        end
      end

      # How much a part can grow a line inside it (a pulse to 2 doubles it).
      def scale_of(part)
        return 1.0 unless part.is_a?(Motion)

        part.scale_bound
      end

      # Room#many: one Room per picture of the group, or nil when the part
      # cannot be split (see Motion#item_rooms).
      def pieces(room)
        rooms = room.part.is_a?(Motion) ? room.part.item_rooms : nil
        return nil unless rooms && rooms.size == room.art.size

        moves = room.ops.select { _1.first == :transform }.freeze
        room.art.items.each_with_index.map do |item, i|
          new(part: Piece.new(part: room.part, index: i), art: item, place: rooms[i], widen: room.widen, ops: moves)
        end
      end

      # How far a picture reaches from the origin under +m+: the farthest
      # point of its shapes (circles and ellipses exactly, rectangles and
      # paths by their corners and curves), lines and effects as in its
      # box. A moving part reaches the corners of its room. nil when empty.
      def reach(node, m = IDENTITY)
        case node
        when Circle then ellipse_reach(node.r, node.r, m)
        when Ellipse then ellipse_reach(node.rx, node.ry, m)
        when Rect, Space then box_reach(Box.of_rect(node.w, node.h, IDENTITY), m)
        when Text then node.string.empty? ? nil : box_reach(Box.of_rect(node.estimated_width, node.size * 1.2, IDENTITY), m)
        when Path then path_reach(node, m)
        when Transformed then reach(node.art, m * node.matrix)
        when Styled then styled_reach(reach(node.art, m), node.style, m)
        when Many then styled_reach(node.items.filter_map { reach(_1, m) }.max, node.style, m)
        when Shared, Tiling then reach(node.art, m)
        else
          box = node.box(m)
          box && box_reach(box, IDENTITY)
        end
      end

      private

      def resolve_now(node, seen)
        case node
        when Room then resolve(node.art, seen)
        when Many
          items = node.items.map { resolve(_1, seen) }
          style = resolve_style(node.style, seen)
          same = style.equal?(node.style) && items.each_with_index.all? { |item, i| item.equal?(node.items[i]) }
          same ? node : Many.new(items, style)
        when Transformed
          art = resolve(node.art, seen)
          art.equal?(node.art) ? node : Transformed.new(art, node.matrix)
        when Styled
          art = resolve(node.art, seen)
          style = resolve_style(node.style, seen)
          art.equal?(node.art) && style.equal?(node.style) ? node : Styled.new(art, style)
        when Shared
          art = resolve(node.art, seen)
          art.equal?(node.art) ? node : Shared.new(art)
        when Tiling
          art = resolve(node.art, seen)
          art.equal?(node.art) ? node : Tiling.new(art)
        else node
        end
      end

      # A clip's window may be a moving part too.
      def resolve_style(style, seen)
        window = style[:effects]&.[](:clip)
        return style unless window

        found = resolve(window, seen)
        found.equal?(window) ? style : style.merge(effects: style[:effects].merge(clip: found).freeze)
      end

      def box_reach(box, m)
        [[box.x0, box.y0], [box.x1, box.y0], [box.x1, box.y1], [box.x0, box.y1]].map { Math.hypot(*m.apply(*_1)) }.max
      end

      def styled_reach(reach, style, m)
        return nil unless reach

        reach += Style.stroke_width(style) / 2.0 * m.stretch if Style.stroked?(style)
        style[:effects]&.each do |key, value|
          case key
          when :glow, :blur then reach += Effects.spill(key, value) * m.stretch
          when :shadow
            reach += Math.hypot(*m.linear.apply(value[:right], value[:down])) + Effects.spill(key, value) * m.stretch
          when :clip
            window = reach(value, m)
            return nil unless window

            reach = [reach, window].min
          end
        end
        reach
      end

      # The farthest point of an ellipse with radii rx, ry under m.
      def ellipse_reach(rx, ry, m)
        a = m.a * rx
        b = m.b * rx
        c = m.c * ry
        d = m.d * ry
        if m.e.zero? && m.f.zero? # centred: the largest stretch, exactly
          s = (a * a + b * b + c * c + d * d) / 2.0
          det = a * d - b * c
          return Math.sqrt(s + Math.sqrt([s * s - det * det, 0.0].max))
        end

        far = lambda do |angle|
          cos = Math.cos(angle)
          sin = Math.sin(angle)
          Math.hypot(m.e + a * cos + c * sin, m.f + b * cos + d * sin)
        end
        farthest(far, 0.0, 2 * Math::PI, 64)
      end

      def path_reach(path, m)
        best = nil
        current = [0.0, 0.0]
        path.commands.each do |name, *n|
          case name
          when :move, :line
            current = m.apply(n[0], n[1])
            best = [best || 0.0, Math.hypot(*current)].max
          when :cubic
            p0 = current
            p1 = m.apply(n[0], n[1])
            p2 = m.apply(n[2], n[3])
            p3 = m.apply(n[4], n[5])
            far = lambda do |t|
              u = 1 - t
              x = u * u * u * p0[0] + 3 * u * u * t * p1[0] + 3 * u * t * t * p2[0] + t * t * t * p3[0]
              y = u * u * u * p0[1] + 3 * u * u * t * p1[1] + 3 * u * t * t * p2[1] + t * t * t * p3[1]
              Math.hypot(x, y)
            end
            best = [best || 0.0, farthest(far, 0.0, 1.0, 16)].max
            current = p3
          end
        end
        best
      end

      # The largest value of +f+ on [from, to]: sampled +count+ times, then
      # each of the two best samples narrowed down (golden section) to
      # about a billionth of the interval.
      def farthest(f, from, to, count)
        step = (to - from) / count
        samples = (0..count).map { |i| [f.call(from + i * step), i] }
        best = samples.map(&:first).max
        samples.max_by(2, &:first).each do |_, i|
          lo = from + [i - 1, 0].max * step
          hi = from + [i + 1, count].min * step
          60.times do
            m1 = hi - (hi - lo) * 0.618033988749895
            m2 = lo + (hi - lo) * 0.618033988749895
            f.call(m1) < f.call(m2) ? lo = m1 : hi = m2
          end
          best = [best, f.call((lo + hi) / 2)].max
        end
        best
      end
    end
  end

  Room.prepend(Memo::Boxes)

  # Words flushed by a row or a column (Text.flush) reach into a Room's
  # picture, and are written down for a canvas build.
  Text.singleton_class.prepend(Module.new do
    def flush(art, x: nil, y: nil) = art.is_a?(Asobi::Room) ? art.flushed(x:, y:) : super
  end)

  # The clock parts of a canvas build (DESIGN.md section 16, "Canvas リール
  # v1" and "時計の部品"): pictures whose drawing a clock (or a reaction)
  # turns. Asobi::Clock.of(picture) answers the picture with every moving
  # part as one of these; each is written as the reel node of the same
  # name. They are drawn only by a canvas build (painter.word, .frames,
  # .react, .later, .hole), never by SVG. Their box is their room.
  module Clock
    # The colour a shift_color word paints: a look that has it is drawn in
    # the colour of the nearest shift_color word around it (the reel's
    # fill_shift / stroke_shift). Ruby paints the word's picture with it as
    # 0.3 painted the colour, so it is exactly where the colour was.
    SHIFT = "asobi:shift"

    # ["word", {is, every, delay?, peak?, params}, child, room]
    #   is      "spin" "pulse" "sway" "orbit" "fade" "flash" "bounce" "drift"
    #           "shift_color"
    #   every   seconds (Float, not rounded); delay seconds (0.0: none)
    #   peak    seconds of value 1, or nil (every), only under a value react
    #   params  Hash with Symbol keys, as the reel: clockwise (false only),
    #           to, by, radius, from, height, dx, dy; shift_color from/to are
    #           CSS colour Strings
    #   child   the picture it moves (may hold clock parts)
    #   room    Box: the room, in the coordinates the node is drawn in
    Word = Data.define(:is, :every, :delay, :peak, :params, :child, :room) do
      include Node

      def box(m) = Clock.room_box(room, m)
    end

    # ["frames", index, every, delay, room(, child)]
    #   count   how many frames (60 a second, at most 3,600; 61 for a value)
    #   frame   ->(i, count) { the picture of frame i of count }, any count:
    #           frame i is the moment every * i / count (for a value, i / 60
    #           of the way to peak, the last at the loop's end). Holes are
    #           Clock::Hole.
    #   child   what a Hole draws, or nil
    #   value   true when the frames follow a value (61 of them)
    #   key     the same object for frames parts that share one table
    #           (frame i the same for all), else nil
    Frames = Data.define(:every, :delay, :room, :child, :count, :frame, :value, :key) do
      include Node

      def box(m) = Clock.room_box(room, m)
    end

    # ["react", {turn, key?, from?, what?|band?, sound?|note?}, child]:
    # the fields of Drawing.turn (turn "click" "hover" "key" "beat" "value").
    React = Data.define(:turn, :fields, :child) do
      include Node

      def box(m) = child.box(m)
    end

    # ["later", seconds, child]: the child +seconds+ earlier on its clocks.
    Later = Data.define(:seconds, :child) do
      include Node

      def box(m) = child.box(m)
    end

    # ["hole"]: inside a frame only, where the frames part's child is drawn.
    Hole = Data.define do
      include Node

      def box(_m) = nil
    end

    def self.room_box(room, m)
      return nil unless room
      return room if m.identity?

      Box.around([[room.x0, room.y0], [room.x1, room.y0], [room.x1, room.y1], [room.x0, room.y1]].map { m.apply(*_1) })
    end
  end
end
