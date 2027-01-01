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
      base && widen.positive? ? base.grow(wider) : base
    end

    # How many times thicker a line around the Room gets in it, with the words
    # used on it (Style.thickest). Has its picture a line of its own?
    def times
      ops.reduce(Asobi::Room.scale_of(part, place)) { |all, (name, m)| name == :transform ? all * Asobi::Room.most_stretch(m) : all }
    end

    def lined?(node = art)
      node = node.art while node.is_a?(Asobi::Transformed)
      node.is_a?(Asobi::Styled) && node.style.key?(:stroke)
    end

    # How far the part's pictures get from the centre of its room (see
    # Motion#room_reach; one item of a group: Motion#item_reaches), grown
    # as the room is; nil when not known.
    def room_reach
      reach =
        if part.is_a?(Asobi::Room::Piece)
          part.part.is_a?(Asobi::Motion) ? part.part.item_reaches&.[](part.index) : nil
        elsif part.is_a?(Asobi::Motion) && !place.is_a?(Asobi::Box)
          part.room_reach(place)
        end
      reach && (widen.positive? ? reach + wider : reach)
    end

    def inspect = "#<Asobi::Room #{part.inspect}#{ops.empty? ? "" : " #{ops.map(&:first).join(" ")}"}>"
    alias_method :to_s, :inspect

    # The room after the words used on it, under +m+: the room's corners
    # moved by every transform (where they turn, no farther out than the
    # part reaches: see Clock.room_box), grown by every effect.
    def box(m) = outside(ops.size, m)

    # The room as a rectangle [x0, y0, x1, y1] (a Box), before any word.
    def corners(box) = [[box.x0, box.y0], [box.x1, box.y0], [box.x1, box.y1], [box.x0, box.y1]]

    # --- the building blocks of art.rb, on a Room ---------------------------
    # Each applies the block to the picture at this moment (as 0.3 did) and
    # writes the word down for a canvas build.

    def transformed(matrix)
      return self if matrix.identity? && !Asobi.blended?(art)

      grown(Asobi.transform(art, matrix), [:transform, matrix])
    end

    def restyled(&edit)
      probe = edit.call({})
      widen = Asobi::Style.stroked?(probe) ? Asobi::Style.stroke_width(probe) / 2.0 : 0.0
      grown(Asobi.restyle(art, &edit), [:restyle, edit], widen:)
    end

    # The word +step+ with a value (values.rb) went into the picture of this
    # moment, which is now +art+.
    def valued(art, step) = grown(art, [:value, step], widen: step.width / 2.0)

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

    # Without the effect +key+ (or its own :opacity), which another that
    # follows a value takes the place of.
    def stripped(key)
      return self if Asobi::Clock.free?(art, key)

      grown(key == :opacity ? Asobi::Clock.strip_opacity(art) : Asobi::Clock.strip(art, key), [:strip, key])
    end

    def flushed(x: nil, y: nil)
      flushed = Asobi::Text.flush(art, x:, y:)
      flushed.equal?(art) ? self : grown(flushed, [:flush, x, y])
    end

    def thinned(corners, m)
      thin = Asobi::Kaleidoscope.thin(art, corners, m)
      thin.equal?(art) ? self : grown(thin, [:thin])
    end

    # The room with nothing in it at this moment.
    def away = grown(Many.new([]), [:thin])

    # Many.of(room): the group of this moment, its pictures where they are.
    # A part that moves each picture of a group the same way (a motion word
    # on a Many) is split into one Room per picture, each with its own
    # room, so arranging them is the same at every moment (D11). Any other
    # part answers its picture at this moment, as 0.3 did, and a canvas
    # build draws that step as frames (Room.baked!). +by_room+: see Many.of.
    def many(by_room = false)
      art = self.art
      art = Asobi::Value.by_room(art) if by_room && !(part.is_a?(Motion) && part.item_rooms)
      group = art.is_a?(Many) ? art : Asobi::Value.group(art)&.many
      return Many.new([self]) unless group

      pieces = Asobi::Room.pieces(self, group)
      return Many.new(pieces, group.style) if pieces

      Asobi::Room.baked!
      group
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

    # What a line put on it from outside grows the room by: the part makes it
    # thicker where it is bigger (known once the room is: see
    # Motion#scale_bound).
    def wider = widen * [Asobi::Room.scale_of(part, place), 1.0].max

    # The box a gradient on +group+ spreads over without a spread: its
    # pictures' boxes together (see Drawing.style).
    def natural(group) = Asobi::Box.union(group.items.map { _1.box(IDENTITY) })

    def grown(changed, op, widen: 0.0)
      self.class.new(part:, art: changed, place:, widen: self.widen + widen, ops: (ops + [op]).freeze)
    end

    def outside(k, m)
      if k.zero?
        return nil unless room
        return room if m.equal?(IDENTITY)

        return Asobi::Clock.room_box(room, m) { room_reach }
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

    class << self
      def made = Thread.current[MADE] || 0

      # The Room of +part+ (a Motion) whose picture now is +art+.
      def make(part, art, place = nil) = new(part:, art:, place:)

      # Note that a step could not be kept as parts (see Room#many).
      def baked! = (Thread.current[BAKED] = true if watched?)

      # Are two boxes (or nils) the same, to 1e-9?
      def same_box?(a, b)
        return a.nil? && b.nil? if a.nil? || b.nil?

        [a.x0 - b.x0, a.y0 - b.y0, a.x1 - b.x1, a.y1 - b.y1].all? { _1.abs < 1e-9 }
      end

      # Does somebody want to know of such a step (watching_bakes)?
      def watched? = !Thread.current[BAKED].nil?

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
      # every slice of a kaleidoscope shares) gives one answer. Nothing is
      # kept from one call to the next: the pictures known to hold no Room
      # were once kept in an ObjectSpace::WeakMap, which crashed Ruby 3.3's
      # garbage collector (DESIGN.md section 14).
      def resolve(node, seen = {}.compare_by_identity)
        seen.fetch(node) { seen[node] = resolve_now(node, seen) }
      end

      # How much a part can grow a line inside it (a pulse to 2 doubles it).
      def scale_of(part, place = nil)
        part = part.part while part.is_a?(Piece)
        part.is_a?(Motion) ? part.scale_bound(place.is_a?(Box) ? nil : place) : 1.0
      end

      # Room#many: one Room per picture of the +group+ it shows, or nil when
      # the part cannot be split (see Motion#item_rooms).
      def pieces(room, group = room.art)
        rooms = room.part.is_a?(Motion) ? room.part.item_rooms : nil
        return nil unless rooms && rooms.size == group.size

        moves = room.ops.select { _1.first == :transform }.freeze
        group.items.each_with_index.map do |item, i|
          new(part: Piece.new(part: room.part, index: i), art: item, place: rooms[i], widen: room.widen, ops: moves)
        end
      end

      # How far a picture reaches from the origin under +m+: the farthest
      # point of its shapes (circles and ellipses exactly, rectangles and
      # paths by their corners and curves), lines and effects as in its
      # box. A moving part (a Room, a reacting picture, a clock part)
      # reaches its reach around the centre of its room, moved by m, and no
      # farther than the corners of its box. nil when empty.
      def reach(node, m = IDENTITY)
        case node
        when Circle then ellipse_reach(node.r, node.r, m)
        when Ellipse then ellipse_reach(node.rx, node.ry, m)
        when Rect, Space, Image then box_reach(Box.of_rect(node.w, node.h, IDENTITY), m)
        when Text then node.string.empty? ? nil : box_reach(Box.of_rect(node.estimated_width, node.size * 1.2, IDENTITY), m)
        when Path then path_reach(node, m)
        when Transformed then reach(node.art, m * node.matrix)
        when Styled then styled_reach(reach(node.art, m), node.style, m)
        when Many
          line = Style.stroked?(node.style) ? node.layers.map { Style.thickest(_1) }.max : nil
          styled_reach(node.layers.filter_map { reach(_1, m) }.max, node.style, m, line)
        when Shared then reach(node.art, m)
        when Tiling then reach(node.plan || node.art, m) # (as big as its box says)
        when Room then stand_in_reach(node, m)
        when Reaction
          range = node.room_range
          moving_reach(node.box(m), node.motion.room(range), node.motion.room_reach(range), m)
        when Clock::Word, Clock::Frames then moving_reach(node.box(m), node.room, Clock.reach_of(node), m)
        when Clock::React, Clock::Later then reach(node.child, m)
        else
          box = node.box(m)
          box && box_reach(box, IDENTITY)
        end
      end

      # The largest factor by which +m+ stretches a length (in any direction).
      def most_stretch(m)
        s = (m.a * m.a + m.b * m.b + m.c * m.c + m.d * m.d) / 2.0
        det = m.a * m.d - m.b * m.c
        Math.sqrt(s + Math.sqrt([s * s - det * det, 0.0].max))
      end

      private

      def resolve_now(node, seen)
        case node
        when Room then resolve(node.art, seen)
        when Many
          items = node.change_items { resolve(_1, seen) }
          style = resolve_style(node.style, seen)
          same = style.equal?(node.style) && items.each_with_index.all? { |item, i| item.equal?(node.items[i]) }
          same ? node : Many.new(items, over_rooms(style) { Box.union(node.items.map { _1.box(IDENTITY) }) })
        when Transformed
          art = resolve(node.art, seen)
          art.equal?(node.art) ? node : Transformed.new(art, node.matrix)
        when Styled
          art = resolve(node.art, seen)
          style = resolve_style(node.style, seen)
          return node if art.equal?(node.art) && style.equal?(node.style)

          Styled.new(art, over_rooms(style) { node.art.box(IDENTITY) })
        when Shared
          art = resolve(node.art, seen)
          art.equal?(node.art) ? node : node.class.new(art)
        when Tiling
          art = resolve(node.art, seen)
          art.equal?(node.art) ? node : Tiling.new(art)
        when ValuePart then node.resolved
        else node
        end
      end

      # A gradient on pictures that hold moving parts spreads over the box
      # they take with their rooms (the block answers it), not over the box
      # of this moment: one sheet, the same at every moment, as a canvas
      # build draws it (DESIGN.md section 16, "ほかに場所を使う決まり").
      def over_rooms(style)
        return style if style.key?(:spread) || !(style[:fill].is_a?(Gradient) || style[:stroke].is_a?(Gradient))

        spread = yield
        spread ? style.merge(spread:).freeze : style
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

      # A Room: its part's reach moved by m and the words used on it (an
      # effect spills past it: then the corners of its box).
      def stand_in_reach(room, m)
        box = room.box(m)
        return box && box_reach(box, IDENTITY) if room.ops.any? { _1.first == :affect }

        whole = room.ops.reverse_each.reduce(m) { |turned, (name, a)| name == :transform ? turned * a : turned }
        moving_reach(box, room.room, room.room_reach, whole)
      end

      # A moving part whose box under m is +box+, whose room is +room+ and
      # whose pictures get +r+ from its centre (nil: not known).
      def moving_reach(box, room, r, m)
        return nil unless box

        corners = box_reach(box, IDENTITY)
        return corners unless room && r

        x, y = m.apply(room.cx, room.cy)
        [corners, Math.hypot(x, y) + r * most_stretch(m)].min
      end

      # +thicker+: how many times wider the line gets inside (Style.thickest).
      def styled_reach(reach, style, m, thicker = nil)
        return nil unless reach

        reach += Style.stroke_width(style) / 2.0 * farthest_stretch(m) * (thicker || 1.0) if Style.stroked?(style)
        style[:effects]&.each do |key, value|
          value, n = value.is_a?(Effects::Stretched) ? [value.value, m * value.matrix] : [value, m]
          case key
          when :glow, :blur then reach += Effects.spill(key, value) * farthest_stretch(n)
          when :shadow
            reach += Math.hypot(*n.linear.apply(value[:right], value[:down])) + Effects.spill(key, value) * farthest_stretch(n)
          when :clip
            window = reach(value, m)
            return nil unless window

            reach = [reach, window].min
          end
        end
        reach
      end

      # most_stretch, and just m.stretch (as ever) when it is the same.
      def farthest_stretch(m) = m.even? ? m.stretch : most_stretch(m)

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
  # picture, and are written down for a canvas build; and into clock parts.
  Text.singleton_class.prepend(Module.new do
    def flush(art, x: nil, y: nil)
      art.is_a?(Asobi::Room) || art.is_a?(Asobi::Clock::Ticking) ? art.flushed(x:, y:) : super
    end
  end)

  # The clock parts of a canvas build (DESIGN.md section 16, "Canvas リール
  # v1" and "時計の部品"): pictures whose drawing a clock (or a reaction)
  # turns. Asobi::Clock.of(picture) answers the picture with every moving
  # part as one of these; each is written as the reel node of the same
  # name. They are drawn only by a canvas build (painter.word, .frames,
  # .react, .later, .hole), never by SVG. Their box is their room.
  #
  # Clock.of runs each Motion.combine block (and each animate block on a
  # moving picture) once, with the clock parts as Rooms (Clock::Live), so
  # the words of art.rb reach them as they reach a Room ("部品に届いた言葉"):
  # moves, places, effects and gradients stay outside; one colour, lines
  # and opacity go inside, as they went into the picture of every moment.
  # Where a step cannot be kept on a clock part it raises Unexpressible,
  # and Clock.of draws that motion as frames of 0.3's pictures instead:
  # always the same picture, only heavier.
  module Clock
    # The colour a shift_color word paints: a look that has it is drawn in
    # the colour of the nearest shift_color word around it (the reel's
    # fill_shift / stroke_shift). Ruby paints the word's picture with it as
    # 0.3 painted the colour, so it is exactly where the colour was.
    SHIFT = "asobi:shift"
    PROBE = "asobi:probe" # a colour that is never drawn (Word#painted)

    # A step a clock part cannot keep (see above).
    class Unexpressible < StandardError; end

    # A frame of frames that seemed to keep theirs cannot be kept after all:
    # Clock.of starts again without them (Builder#tried).
    class Unkept < StandardError; end

    # A preview's guess at a room (Clock.of with guesses:) was about to go
    # into a frame: the preview is made again with the real rooms (see
    # Canvas::Build).
    class Guessed < StandardError; end

    # Every clock node, and the stand-ins Clock.of uses while it works.
    module Ticking; end

    MOVING = %w[spin pulse sway orbit bounce drift].freeze # move, turn or resize
    TURNING = %w[spin sway].freeze # turn
    SHIFTING = %w[orbit bounce drift].freeze # move, all of it alike
    SEE_THROUGH = %w[fade flash].freeze # set the opacity
    # Clock.respread?: the turns (degrees) a group with a radial gradient is
    # tried at, and how much they may change the gradient (its radius, or
    # where its centre is, against the radius) for it to count as round:
    # 2 %, well within what the pixel check takes for the same picture
    # (8/255). A fan of 10 petals turned changes it by 1.2 %, a ring of 12
    # dots by 2.9 %.
    ROUND_TURNS = [7.3, 19.1, 31.7, 45.0, 58.9, 73.4].freeze
    ROUND = 0.02

    # Thread.current: the notes of the Clock.of at work (see Clock.note).
    NOTE = :asobi_clock_notes
    # Thread.current: true while Clock.of works.
    BUILDING = :asobi_clock_building
    # Thread.current: true while a Clock.of with guesses: works (a preview).
    GUESSING = :asobi_clock_guessing
    # Thread.current: true while a frame is being made (see Clock.framed).
    FRAMING = :asobi_clock_framing
    # Thread.current: the Keeping of the canvas build at work.
    KEEPING = :asobi_clock_keeping
    # Thread.current: who to ask whether to stop (see Clock.unless_stopped).
    STOP = :asobi_clock_stop
    # The notes a changed part keeps (Clock.note).
    CARRIED = %i[owners peaks d1 holes guessed looked].freeze

    # --- the frames of a frames part, and the room measured from them -----------

    # What a room may be until someone asks for it (Frames#measured,
    # Motion#measured): it is measured from the pictures of frames, which a
    # canvas build makes anyway, one after another.
    #   box    the room (nil: nothing is ever drawn); what is still to be
    #          made for it is made now
    #   any?   whether there is one, making as little as that takes
    #   step   makes one more picture for it; true when none was left to make
    module Pending; end

    # The pictures a canvas build keeps, from when they are made for a room
    # to when they are asked for as frames (Film): at most +left+, counted
    # in small ones (weight). +staying+: a preview's, which are for the
    # whole reel after it (of films that stay with their motion:
    # Motion#film), so a frame leaves its picture there. Without one
    # (outside a build) nothing is kept.
    class Keeping
      ALL = 250_000 # (of 300 dots each, 830 frames: some 130 MB; led_wall is 244,800)
      FEW = 60_000 # in a preview

      attr_reader :staying

      def initialize(left, staying: false)
        @left = left
        @staying = staying
        @films = {}.compare_by_identity
      end

      # May +film+ keep +picture+, its frame +k+?
      def keep?(film, k, picture)
        return false unless film.worth?(k, @staying)

        weight = Keeping.weight(picture)
        return false if weight > @left

        @left -= weight
        @films[film] = true
      end

      def let_go(picture) = @left += Keeping.weight(picture)

      # The build is done: what no frame took is let go.
      def finish = @staying || @films.each_key(&:let_all_go)

      # +picture+ counted in small ones: each picture in its groups, and a
      # long path for more than one. (A sum of thousands is a group in a
      # group for each +, see Many#deep?: no method calls itself here.)
      def self.weight(picture)
        weight = 0
        left = nil
        while picture
          case picture
          when Transformed, Styled then next picture = picture.art
          when Many then (left ||= []).concat(picture.items)
          when Path then weight += picture.commands.size / 4
          end
          weight += 1
          picture = left&.pop
        end
        weight
      end
    end

    # The frames of a frames part, and the room their pictures take
    # together. Each picture is made once, by whoever comes first: the
    # room, when it is needed before the frames are made (a row needs it;
    # the pictures are then kept for the frames), or the frame itself,
    # whose box is told as it goes by. So your block runs once a moment.
    #
    #   call(i, count)    the picture of frame i of count (Frames#frame)
    #   at(t, at_end)     the picture at t seconds (+at_end+: the very end
    #                     of the loop), made now
    #   loose(i, count)   [a list of pictures, k]: frame i of count for a
    #                     painter that reads pictures (Canvas::Reader). Each
    #                     may hold what is still to be settled (Settled),
    #                     and tell(k, box) waits for the box of the one
    #                     picture (k nil: nobody waits)
    #
    # The room is measured from +count+ frames of +every+ seconds; with
    # +value+ they go up to +to+ seconds, both ends in.
    class Film
      include Pending

      # What to do about a frame that turns out to be one that cannot be
      # kept (Builder#tried); nil: they all can.
      attr_accessor :fails
      attr_reader :every, :count, :value, :to

      # How many times thicker a line around the pictures made so far gets in
      # them (Style.thickest).
      attr_reader :times

      def initialize(every, count, value: false, to: every, &at)
        @times = 1.0
        @notes = Thread.current[NOTE]
        @at = at
        roll(every, count, value, to)
      end

      def call(i, count)
        picture, k = take(i, count)
        tell(k, picture.box(IDENTITY)) if k
        picture
      end

      def at(t, at_end) = checked { Clock.framed(@notes) { @at.call(t, at_end) } }

      def loose(i, count)
        picture, k = take(i, count)
        [[picture], k]
      end

      def tell(k, box)
        @frames ||= Array.new(@count)
        return if @frames[k]

        @frames[k] = true
        @left -= 1
        return unless box

        @any = true
        @x0 = box.x0 if box.x0 < @x0
        @y0 = box.y0 if box.y0 < @y0
        @x1 = box.x1 if box.x1 > @x1
        @y1 = box.y1 if box.y1 > @y1
        @words = Box.union([@words, box.words]) if box.words
      end

      # The film itself (Settled#core).
      def core = self

      # May a frame look inside a moving part (Room.baked!)? Did frame +k+
      # (nil: any that was made)?
      def looks? = false
      def looked?(_k = nil) = false

      # Is the room known?
      def done? = @left.zero?

      def step
        return true if done?

        @next += 1 while @frames && @frames[@next]
        measure(@next)
        false
      end

      # Every picture there is still to make for the room, made now.
      def run = (nil until step)

      def box
        run
        so_far
      end

      def any?
        step until @any || done?
        @any
      end

      # A preview's guess at the room: the boxes of a few of the frames
      # together (Clock.picks), so never bigger than it. nil when nothing is
      # drawn in them.
      def guess
        Clock.picks(@count).each { measure(_1) unless @frames && @frames[_1] }
        so_far
      end

      # Is the picture of frame +k+ worth keeping? In a preview (+staying+)
      # only the first one is shown.
      def worth?(k, staying) = !staying || k.zero?

      def let_all_go = @frames&.map! { _1 && true }

      def inspect = "#<#{self.class} #{@count} frames, #{@left} to measure>"

      private

      # Start: nothing measured, of +count+ frames.
      def roll(every, count, value, to)
        @rolls = (@rolls || 0) + 1
        @every = every
        @count = count
        @value = value
        @to = to
        @frames = nil # of each frame: nil, or true once its box is told, or the picture kept for it
        @left = count
        @next = @from = 0
        @any = false
        @x0 = @y0 = Float::INFINITY
        @x1 = @y1 = -Float::INFINITY
        @words = nil # (Box#words)
      end

      def so_far = @any ? Box.new(@x0, @y0, @x1, @y1).with_words(@words) : nil

      # The seconds of frame +i+ of +count+, and whether they are the end of
      # the loop.
      def moment(i, count)
        return [@every * i / count, false] unless @value

        t = count > 1 ? @to * i / (count - 1.0) : 0.0
        [t, t >= @every]
      end

      # Which of its own frames frame +i+ of +count+ is (the very same
      # moment), or nil.
      def number(i, count)
        return i if count == @count

        k, rest = @value ? (i * (@count - 1)).divmod([count - 1, 1].max) : (i * @count).divmod(count)
        k if rest.zero? && moment(k, @count) == moment(i, count)
      end

      # The picture of frame +i+ of +count+, and which of its own that is
      # while its box is still to be told. One that was kept is let go, with
      # those before it: frames are made in order, and once, but for those
      # with a hole (a part whose holes are in different looks is split).
      def take(i, count)
        k = number(i, count)
        kept = k && @frames && @frames[k]
        if kept && !true.equal?(kept)
          Room.baked! if looked?(k)
          let_go(k) unless Thread.current[BUILDING] || @fails
          return [kept, nil]
        end
        rolls = @rolls
        picture, box = draw(i, count)
        thicken(picture, i)
        return [picture, nil] unless k && same?(k, rolls)

        waits = @left.positive? && !(@frames && @frames[k])
        again = Thread.current[BUILDING] || Thread.current[KEEPING]&.staying # is it asked for again?
        return [picture, waits ? k : nil] if box == :own && !again

        tell(k, box == :own ? picture.box(IDENTITY) : box) if waits
        keep(k, picture) if again
        [picture, nil]
      end

      # Is frame +k+ of roll +rolls+ the same frame still? (When it has
      # started again since (MotionFilm), the first one is.)
      def same?(k, rolls) = @rolls == rolls || k.zero?

      def keep(k, picture)
        (@frames ||= Array.new(@count))[k] = picture if Thread.current[KEEPING]&.keep?(self, k, picture)
      end

      def let_go(k)
        keeping = Thread.current[KEEPING]
        return if keeping&.staying

        while @from <= k
          kept = @frames[@from]
          if kept && !true.equal?(kept)
            @frames[@from] = true
            keeping&.let_go(kept)
          end
          @from += 1
        end
      end

      # Frame +k+ of its own, made for its box.
      def measure(k)
        return if k >= @count

        throw STOP if Thread.current[STOP]&.call # (see Clock.unless_stopped)
        Memo.turn
        rolls = @rolls
        picture, box = draw(k, @count)
        thicken(picture, k)
        return unless same?(k, rolls)

        tell(k, box == :own ? picture.box(IDENTITY) : box)
        keep(k, picture)
      end

      # (Of more than a few pictures every fourth frame, and the last: it takes time.)
      def thicken(picture, k = 0)
        return if k % 4 != 0 && k != @count - 1 && picture.is_a?(Many) && picture.items.size > 8

        times = Style.thickest(picture)
        @times = times if times > @times
      end

      # Frame +i+ of +count+, made now: its picture, and its box, or :own
      # (the one the picture itself has).
      def draw(i, count) = [at(*moment(i, count)), :own]

      def checked
        yield
      rescue Unexpressible
        raise unless @fails

        @fails.call
        raise Unkept
      end
    end

    # The pictures of +motion+ as it is at each moment (Motion#at), and its
    # room: that of the frames of your own block (over the block's own loop;
    # a moving picture it gets is a Room there: its room), or what no
    # formula covers. When a step of the block looks inside a moving part
    # (Room.baked!), it is measured from its pictures without Rooms, over
    # the whole motion's loop.
    class MotionFilm < Film
      attr_reader :motion

      # +value+: for the room of a value's way out (Motion#room). +only+: the
      # seconds of a loop to have the pictures of, and no more (the room is
      # known, or another film's).
      def initialize(motion, value: false, only: nil)
        plan = motion.plan
        @motion = motion
        @sampled = !plan.is_a?(Motion::Plan::Frames)
        @roomy = !@sampled && plan.source.is_a?(Motion)
        value &&= !@sampled
        every = only || (@sampled ? motion.every : plan.every)
        super(every, value ? Reaction::VALUES : Clock.count_for(every), value:)
        @left = 0 if only
        @asked = !only.nil?
        @own = !value && only.nil? # Motion#film
        @notes = nil # (the motion keeps it, longer than a build)
      end

      # Are its frames those of a loop of +every+ seconds? They are asked
      # for now, if so. (The first says whether the block looks inside a
      # moving part.)
      def shows?(every)
        @asked = true
        measure(0) if @roomy && !@sampled && !@frames
        @asked = @every == every && !@value
      end

      def at(t, at_end) = at_end ? @motion.at_end : @motion.at(t)

      def looks? = @sampled || @roomy
      def looked?(k = nil) = !@looked.nil? && (k.nil? || @looked.key?(k))

      # (A motion's own film is there for the next build. A block may make
      # motions itself and measure them, new ones for every frame: nobody
      # asks for the frames of those.)
      def worth?(k, staying) = @asked && (@own || super)

      # (None when a step looks inside a moving part.)
      def guess
        found = super unless @sampled
        found unless @sampled
      end

      private

      def draw(i, count)
        t, at_end = moment(i, count)
        return [at(t, at_end), :own] unless looks?

        whole = @sampled || done?
        box = :own
        picture, looked = Room.watching_bakes do
          # (After a look, the frames of the block's own loop are measured all
          # the same: the rooms of the parts in them are known from then on.)
          next at(t, at_end) if whole && !(@roomy && @sampled && t < @motion.plan.every)

          roomed = @motion.send(:roomed, t, at_end)
          thicken(roomed) # (by the rooms of the parts in it: all their loop)
          # (the room of a part in it may be measured now, from pictures that look)
          whole ? Room.watching_bakes { roomed.box(IDENTITY) } : box = roomed.box(IDENTITY)
          Room.resolve(roomed)
        end
        return [picture, box] unless looked

        unless whole
          @sampled = true
          roll(@motion.every, Clock.count_for(@motion.every), false, @motion.every)
        end
        Room.baked!
        k = whole ? number(i, count) : (0 if i.zero?)
        (@looked ||= {})[k] = true if k
        [picture, :own]
      end
    end

    # The frames of your block on a moving picture (Builder#live_frames),
    # each a hole in what the block does around it. The room is the
    # motion's (Motion#measured_by): measured with the moving picture's
    # stand-in still there, which +builder+ then takes out.
    class LiveFilm < Film
      attr_reader :motion

      def initialize(motion, builder, every, &)
        super(every, Clock.count_for(every), &)
        @motion = motion
        @builder = builder
      end

      def at(t, at_end) = checked { Clock.framed(@notes) { @builder.still(@at.call(t, at_end)) } }

      def tell(...)
        super
        @motion.room if done? && @motion.measured.equal?(self) # it knows now
      end

      private

      def draw(i, count)
        checked do
          Clock.framed(@notes) do
            picture = @at.call(*moment(i, count))
            thicken(picture)
            [@builder.still(picture), picture.box(IDENTITY)]
          end
        end
      end
    end

    # The frames of the part +node+, each changed by the block (Clock.
    # each_frame). +measure+: for a word that may make them bigger; else
    # their boxes are of no use.
    class Changed < Film
      def initialize(node, measure, &change)
        @film = node.frame
        super(node.every, node.count, value: node.value, to: node.value ? @film.core.to : node.every)
        @measure = measure
        @change = change
      end

      def at(t, at_end) = checked { Clock.framed(@notes) { @change.call(@film.at(t, at_end)) } }
      def times = [super, @film.core.times].max
      def looks? = @film.looks?
      def looked?(k = nil) = @film.looked?(k)

      private

      def draw(i, count)
        [checked { Clock.framed(@notes) { @change.call(@film.call(i, count)) } }, @measure ? :own : nil]
      end
    end

    # The frames of +film+ over +every+ seconds, which the block sees as they
    # are made (Builder#watched). They stay with +film+, and so does the room.
    class Watched < Film
      def initialize(film, every, &look)
        super(every, Clock.count_for(every))
        @film = film
        @look = look
      end

      def at(t, at_end) = @film.at(t, at_end).tap { |picture| checked { @look.call(picture) } }
      def worth?(*) = false

      private

      def draw(i, count) = [@film.call(i, count).tap { |picture| checked { @look.call(picture) } }, nil]
    end

    # The frames a value turns, from 0 to 1 (Builder#by_value), of the part
    # +node+, up to +to+ seconds of its loop.
    class Valued < Film
      def initialize(node, to)
        @film = node.frame
        super(node.every, Reaction::VALUES, value: true, to:)
        @first = node.count
        @fails = @film.fails
      end

      def at(t, at_end) = @film.at(t, at_end)

      private

      # (Frame 0 is the part's own, which may be there already.)
      def draw(i, count) = i.zero? ? [@film.call(0, @first), :own] : super
    end

    # The pictures of +film+ ready to be drawn: their reacting parts as
    # Reacts (Builder#still) and, with +holes+, Clock::Hole for every
    # HoleArt (the last step of Clock.of).
    class Settled
      def self.holed(film) = new(film.is_a?(Settled) ? film.film : film, holes: true)

      attr_reader :film

      def initialize(film, holes: false)
        @film = film
        @holes = holes
        @notes = Thread.current[NOTE]
      end

      def core = @film
      def looks? = @film.looks?
      def looked?(k = nil) = @film.looked?(k)
      def fails = @film.fails
      def run = @film.run
      def call(i, count) = settle(@film.call(i, count))
      def at(t, at_end) = settle(@film.at(t, at_end))
      def loose(i, count) = @film.loose(i, count)
      def tell(k, box) = @film.tell(k, box)

      # One picture of a loose frame. +seen+: what was met already in the
      # pictures of the same part's frame.
      def settle(picture, seen = {}.compare_by_identity)
        Clock.framed(@notes) { Clock.settle(picture, seen, holes: @holes) }
      end
    end

    # The frames of parts side by side (Clock.merge), all in one: the block
    # answers the pictures of a frame, and asks its own for each part's.
    class Joined
      def initialize(&pictures)
        @pictures = pictures
        @notes = Thread.current[NOTE]
      end

      def core = self
      def times = 1.0
      def call(i, count) = Many.new(@pictures.call { |part| part.frame.call(i, count) })
      def loose(i, count) = [@pictures.call { |part| part.frame.core.call(i, count) }, nil]
      def settle(picture, seen) = Clock.framed(@notes) { Clock.settle(picture, seen) }
    end

    # A room the block works out from those of others (+parts+: each a room,
    # or Pending). +any+: there is one as soon as one of them has one.
    class Late
      include Pending

      def initialize(parts, any: true, &work)
        @parts = parts
        @left = parts.grep(Pending)
        @any = any
        @work = work
      end

      def box
        @box = @work.call unless defined?(@box)
        @box
      end

      def any? = @any ? @parts.any? { _1.is_a?(Pending) ? _1.any? : _1 } : !box.nil?

      def step
        @left.shift while !@left.empty? && @left.first.step
        @left.empty?
      end

      def inspect = "#<#{self.class} of #{@parts.size}>"
    end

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
    #   beats   the Beats every was written in, or nil: the reel says every,
    #           delay and peak in beats then (Canvas::Builder#timed)
    Word = Data.define(:is, :every, :delay, :peak, :params, :child, :room, :beats) do
      include Node
      include Ticking

      def initialize(is:, every:, delay:, peak:, params:, child:, room:, beats: nil) = super

      def box(m) = Clock.room_box(room, m) { Clock.reach_of(self) }
      def with(**changes) = Clock.noted(super, self)

      # The building blocks of art.rb, as on the picture it shows at every
      # moment: inside the word wherever that draws the same picture.
      def restyled(&edit)
        raise Unexpressible if is == "shift_color" && Clock.shifty?(edit.call({})) # (the colour of another around it)
        return Clock.reroom(with(child: Asobi.restyle(child, &edit))) unless SEE_THROUGH.include?(is)

        kind = Clock.opacity_kind(edit)
        raise Unexpressible unless kind
        return Clock.reroom(with(child: Asobi.restyle(child, &edit))) if kind == :keep
        return Asobi.restyle(child, &edit) if kind.first == :set # its opacity replaces the word's
        return Clock.reroom(with(child: Asobi.restyle(child, &edit))) if is == "fade" && !params.key?(:from)

        inside = Clock.without_opacity(edit)
        Styled.new(Clock.reroom(with(child: Asobi.restyle(child, &inside))), { opacity: kind.last })
      end

      def painted(colors, all, seen = nil)
        raise Unexpressible if colors.any?(Gradient)

        if is == "shift_color" && colors.include?(SHIFT)
          # a shift_color around this one: its colour wins where it paints,
          # so this word drops out, unless some of its colour is left
          probe = Clock.paint(child, colors.map { _1 == SHIFT ? PROBE : _1 }, all, nil)
          raise Unexpressible if Clock.shift?(probe)

          return Clock.paint(child, colors, all, seen)
        end
        Clock.shifted(self, Clock.paint(child, colors, all, seen))
      end

      def cleared(color, seen)
        inner = Asobi.clear_paint(child, color, seen)
        inner.equal?(child) ? self : Clock.shifted(self, inner)
      end

      def flushed(x:, y:)
        inner = Text.flush(child, x:, y:)
        return self if inner.equal?(child)
        raise Unexpressible if TURNING.include?(is) # 0.3 flushed only the moments it stood straight

        Clock.reroom(with(child: inner))
      end

      def stripped(key)
        inner = Clock.strip(child, key)
        inner.equal?(child) ? self : with(child: inner)
      end
    end

    # ["frames", index, every, delay, room(, child)]
    #   room    Clock.of leaves it Pending (measured) where its frames still
    #           have to be made: asked for (room), they are made now
    #   count   how many frames (60 a second, at most 3,600; 61 for a value)
    #   frame   ->(i, count) { the picture of frame i of count }, any count:
    #           frame i is the moment every * i / count (for a value, i of
    #           count - 1 of the way to the peak, the last at the loop's end
    #           when the peak is the loop). Holes are Clock::Hole. Clock.of
    #           makes them Films.
    #   child   what a Hole draws, or nil
    #   value   true when the frames follow a value (61 of them), :between when
    #           the browser shows also what is between two of them (ValuePart)
    #   key     the same object for frames parts that share one table
    #           (frame i the same for all), else nil
    #   beats   as for Word
    Frames = Data.define(:every, :delay, :room, :child, :count, :frame, :value, :key, :beats) do
      include Node
      include Ticking

      def initialize(every:, delay:, room:, child:, count:, frame:, value:, key:, beats: nil) = super

      alias_method :measured, :room
      def room = (found = measured).is_a?(Pending) ? found.box : found

      # Whether it ever draws anything (whether it has a room).
      def drawn? = (found = measured).is_a?(Pending) ? found.any? : !found.nil?

      def box(m) = Clock.room_box(room, m) { Clock.reach_of(self) }
      def with(**changes) = Clock.noted(super, self)

      # (+same+: how the frames change, so that parts sharing a table and
      # changed the same way still share one; see Clock.each_frame.)
      def restyled(&edit) = Clock.each_frame(self, measure: true, same: [:restyle, edit]) { Asobi.restyle(_1, &edit) }

      def painted(colors, all, _seen = nil)
        Clock.each_frame(self, same: [:paint, colors, all]) { Clock.paint(_1, colors, all, nil) }
      end

      # The whole picture is cleared: every frame, and what its hole draws.
      def cleared(color, seen)
        hole = Clock.note(:holes)[self]
        inner = child && Asobi.clear_paint(child, color, seen)
        Clock.each_frame(self, child: inner, same: [:clear, color]) do |picture|
          done = {}.compare_by_identity
          done[hole] = hole if hole
          Asobi.clear_paint(picture, color, done)
        end
      end

      def flushed(x:, y:) = Clock.each_frame(self, measure: true, same: [:flush, x, y]) { Text.flush(_1, x:, y:) }
      def stripped(key) = Clock.each_frame(self, same: [:strip, key]) { Clock.strip(_1, key) }
    end

    # The frames part that copies share (Clock.merge), with its +pieces+:
    # each part in it and the transform that places it. Under a transform
    # its box is that of each part placed so (as when each copy had frames
    # of its own; D11), not the corners of its room turned, which a turn
    # makes bigger. A changed one (with) is a frames part like any other.
    class SharedFrames < Frames
      def initialize(pieces: nil, **members)
        @pieces = pieces
        super(**members)
      end

      def box(m)
        return super if @pieces.nil? || m.identity?

        Box.union(@pieces.map { |part, matrix| part.box(m * matrix) })
      end
    end

    # ["react", {turn, once?, key?, from?, what?|band?, osc?, midi?, sound?|note?}, child]:
    # the fields of Drawing.turn (turn "click" "hover" "key" "beat" "osc"
    # "midi" "value").
    React = Data.define(:turn, :fields, :child) do
      include Node
      include Ticking

      def box(m) = child.box(m)
      def with(**changes) = Clock.noted(super, self)

      # A motion that reacts (D1) shows its parts' pictures, so words reach
      # inside it; a reacting picture (0.3's Reaction) is one part, and the
      # words stay outside it, as 0.3 drew them.
      def restyled(&edit) = Clock.d1?(self) ? with(child: Asobi.restyle(child, &edit)) : Styled.new(self, edit.call({}))

      def painted(colors, all, seen = nil)
        return with(child: Clock.paint(child, colors, all, seen)) if Clock.d1?(self)

        color = colors.first
        Styled.new(all ? cleared(color, {}.compare_by_identity) : self, Style.paint({}, color))
      end

      def cleared(color, seen)
        inner = Asobi.clear_paint(child, color, seen)
        inner.equal?(child) ? self : with(child: inner)
      end

      def flushed(x:, y:) = Clock.d1?(self) ? with(child: Text.flush(child, x:, y:)) : self
      def stripped(key) = Clock.d1?(self) ? with(child: Clock.strip(child, key)) : self
    end

    # ["later", seconds, child]: the child +seconds+ earlier on its clocks
    # (the page's and a reaction's): a copy of a trail.
    Later = Data.define(:seconds, :child) do
      include Node
      include Ticking

      def box(m) = child.box(m)
      def with(**changes) = Clock.noted(super, self)
      def restyled(&edit) = with(child: Asobi.restyle(child, &edit))
      def painted(colors, all, seen = nil) = with(child: Clock.paint(child, colors, all, seen))

      def cleared(color, seen)
        inner = Asobi.clear_paint(child, color, seen)
        inner.equal?(child) ? self : with(child: inner)
      end

      def flushed(x:, y:) = with(child: Text.flush(child, x:, y:))
      def stripped(key) = with(child: Clock.strip(child, key))
    end

    # The moving picture of a trail, written once for all its copies. A colour
    # or a line that one copy gets goes into the picture, as on a picture that
    # stands alone: around it, the picture's own would win. (Copies that get the
    # same are drawn from one picture still.)
    class Traced < Shared
      # Is +node+ a copy of a trail, fainter?
      def self.copy?(node)
        art = node.art
        node.style.keys == [:opacity] && (art.is_a?(Traced) || (art.is_a?(Later) && art.child.is_a?(Traced)))
      end

      def restyled(&edit) = Traced.new(Asobi.restyle(art, &edit))
      def painted(colors) = (Clock.note(:traced)[self] ||= {})[colors] ||= Traced.new(Asobi.paint(art, colors))
    end

    # ["hole"]: inside a frame only, where the frames part's child is drawn.
    # It takes the room of what it stands for (HoleArt's +children+), or an
    # effect around it would have nothing to paint on. All holes are ==.
    Hole = Data.define do
      include Node
      include Ticking

      attr_reader :children

      def initialize(children: [])
        @children = children
        super()
      end

      def box(m) = Box.union(@children.map { _1.box(m) })
      def restyled(*) = raise(Unexpressible)
      def painted(*) = raise(Unexpressible)
      def cleared(*) = raise(Unexpressible)
      def flushed(**) = raise(Unexpressible)
      def stripped(*) = raise(Unexpressible)
    end

    # Where a frames part's child goes while Clock.of makes its frames (a
    # Hole at the end): +children+ are the pictures it stands for. A word
    # on it is kept only when wrapping the hole in it draws what 0.3 drew
    # by changing the picture inside (see Clock.wraps?); else the picture
    # goes there itself, where it can (Builder#fill). +worn+: the look
    # that a word before put around it (f.stroke(:white).colored(:red)).
    HoleArt = Data.define(:children) do
      include Node
      include Ticking

      def box(m) = Box.union(children.map { _1.box(m) })

      # The pictures that a look on the hole is for.
      def dressed = children

      def restyled(worn = Style::NONE, &edit)
        probe = Style.clean(edit.call(worn))
        refuse unless dressed.all? { Clock.wraps?(_1, probe, edit, worn) }

        Styled.new(self, probe)
      end

      def painted(colors, all, _seen = nil, worn: Style::NONE)
        color = colors.first
        refuse if all || colors.size > 1 || color.is_a?(Gradient)

        restyled(worn) { Style.paint(_1, color) }
      end

      def cleared(color, _seen) = children.all? { Asobi.clear_paint(_1, color).equal?(_1) } ? self : refuse
      def flushed(x:, y:) = children.all? { Text.flush(_1, x:, y:).equal?(_1) } ? self : refuse
      def stripped(key) = children.all? { Clock.strip(_1, key).equal?(_1) } ? self : refuse
      def unfaded = children.all? { (style = Clock.target_style(_1)) && !style.key?(:opacity) } ? self : refuse

      private

      # The picture itself is to be changed, which a hole cannot do.
      def refuse
        Clock.note(:builder)[:now]&.fill(self)
        raise Unexpressible
      end
    end

    # A moving part handed to a block while Clock.of runs it (Motion.combine's
    # block, an animate block on a moving picture): a Room whose picture is
    # the part's clock part, not its picture at one moment, so every word
    # reaches it as it reaches a Room. Looking inside it (Many.of, items ...)
    # is Unexpressible, unless the part splits into one part per picture
    # (a motion word or shift_color on a group: Clock.split).
    class Live < Room
      # 0.3 turned (or stretched) the picture of the moment inside, and a
      # gradient on a group in it was spread again over the turned box
      # (see Clock.respread?), which the part turned as it is cannot draw.
      def transformed(matrix)
        raise Unexpressible unless (matrix.b.zero? && matrix.c.zero? && matrix.a.abs == matrix.d.abs) || !Clock.respread?(art)

        super
      end

      def many(_by_room = false)
        return Many.new([self]) unless Clock.many?(art)

        split = Clock.split(art)
        rooms = part.is_a?(Motion) ? part.item_rooms : nil
        raise Unexpressible unless split && rooms && rooms.size == split.first.size

        moves = ops.select { _1.first == :transform }.freeze
        items = split.first.each_with_index.map do |item, i|
          self.class.new(part: Room::Piece.new(part:, index: i), art: item, place: rooms[i], widen:, ops: moves)
        end
        Many.new(items, split.last)
      end

      # The same effect inside the part is taken off first (as Asobi.affect
      # does with Effects.strip, which does not go into clock parts).
      def affected(key, value) = grown(Asobi.affect(Clock.strip(art, key), key, value), [:affect, key, value])

      def method_missing(name, ...)
        raise Unexpressible if Many.method_defined?(name) || Enumerable.method_defined?(name)

        super
      end

      def respond_to_missing?(name, include_private = false) = Many.method_defined?(name) || super
    end

    # The hole of a table of frames that many pictures share (one_by_one of
    # an animate block): the block may not measure it, as each picture
    # that goes in it has its own size.
    class HoleLive < Live
      def box(_m) = raise(Unexpressible)
    end

    class << self
      # +thing+ (a picture or a Motion) for a canvas build: every moving
      # part a clock part (see Clock). +guesses+: for a preview, which
      # shows only the first frame of each frames part, an identity Hash:
      # a frames part made outside every frame takes a guess at its room
      # from a few of its frames (Builder#guess), and is noted in it. A
      # guess never goes into a frame (Guessed).
      def of(thing, guesses: nil)
        outer = Thread.current[NOTE]
        building = Thread.current[BUILDING]
        guessing = Thread.current[GUESSING]
        notes = (Thread.current[NOTE] ||= Hash.new { |table, kind| table[kind] = {}.compare_by_identity })
        notes[:guessed] = guesses if guesses
        at_work = notes[:builder][:now]
        notes[:builder][:now] = builder = Builder.new
        Thread.current[BUILDING] = true
        Thread.current[GUESSING] = !guesses.nil?
        builder.tree(thing)
      ensure
        notes[:builder][:now] = at_work if outer
        Thread.current[NOTE] = outer
        Thread.current[BUILDING] = building
        Thread.current[GUESSING] = guessing
      end

      # Does a preview's Clock.of take guesses here (outside every frame)?
      def guessing? = Thread.current[GUESSING] == true && !framing?

      # Is a Clock.of at work?
      def building? = Thread.current[BUILDING] == true

      # Does the Clock.of at work start again, as a frame cannot be kept
      # after all (Builder#tried)?
      def again? = building? && note(:builder)[:now].again?

      # Is a frame being made?
      def framing? = Thread.current[FRAMING] == true

      # Run the block as the making of a frame (framing?), with the +notes+
      # of the Clock.of that made what makes it: a canvas build asks for its
      # frames after Clock.of has answered.
      def framed(notes)
        outer = Thread.current[NOTE]
        framing = Thread.current[FRAMING]
        Thread.current[NOTE] = notes
        Thread.current[FRAMING] = true
        yield
      ensure
        Thread.current[NOTE] = outer
        Thread.current[FRAMING] = framing
      end

      # A picture of a frame ready to be drawn (see Settled).
      def settle(picture, seen = {}.compare_by_identity, holes: true)
        still = note(:builder)[:now].still(picture, resolved: true)
        holes && !holeless?(still) ? holes(still, seen) : still
      end

      # Run the block with a canvas build's +keeping+ (Keeping).
      def keeping(keeping)
        outer = Thread.current[KEEPING]
        Thread.current[KEEPING] = keeping
        yield
      ensure
        Thread.current[KEEPING] = outer
      end

      # Run the block, and answer [its answer]; or nil, at once, when
      # +stop+ (a callable, or nil: never) answers true. It is asked before
      # each frame that is made for a room: a picture that needs a room
      # first (a gradient over what moves, a row) has all of them made in
      # one piece of a build, and a newer save should not wait for that
      # (Sketch.finish_some). What was measured so far stays right.
      def unless_stopped(stop)
        outer = Thread.current[STOP]
        Thread.current[STOP] = stop
        catch(STOP) { [yield] }
      ensure
        Thread.current[STOP] = outer
      end

      # The frames a preview measures of +count+ (frame i is the moment
      # every * i / count): Reel::PREVIEW_MOMENTS of them, evenly over the
      # loop, the first among them (all of them when there are fewer), as
      # the SVG preview measures its reel.
      def picks(count) = Array.new(Reel::PREVIEW_MOMENTS) { |k| k * count / Reel::PREVIEW_MOMENTS }.uniq

      # Does +node+ hold a frames part whose room a preview guessed (or
      # what was measured from one: a word around it, a window)? +guesses+:
      # the frames parts with guessed rooms (Clock.of's guesses).
      def guessed?(node, guesses = note(:guessed))
        !guesses.empty? && holds_guess?(node, guesses, {}.compare_by_identity)
      end

      # The picture a clock part shows at page time +t+: Ruby's reading of
      # the reel's clocks (for tests). +drives+ is every React's drive (the
      # seconds since it started, or the value), or a Hash of them by React.
      def at(node, t, drives = 0.0) = Reading.new(drives).at(node, t.to_f, nil)

      # The box of +room+ (a Box) under +m+: its corners moved. Where m
      # turns it, the block may answer how far the pictures in the room get
      # from its centre (its reach, or nil); the box is then no bigger than
      # that circle's box (a round thing turned stays its own size, not the
      # size its room's corners sweep).
      def room_box(room, m)
        return nil unless room
        return room if m.identity?

        corners = [[room.x0, room.y0], [room.x1, room.y0], [room.x1, room.y1], [room.x0, room.y1]]
        turned = Box.around(corners.map { m.apply(*_1) }).with_words(room_box(room.words, m))
        return turned unless block_given? && !(m.b.zero? && m.c.zero?)

        r = yield
        return turned unless r

        x, y = m.apply(room.cx, room.cy)
        dx = r * Math.hypot(m.a, m.c)
        dy = r * Math.hypot(m.b, m.d)
        Box.new([turned.x0, x - dx].max, [turned.y0, y - dy].max, [turned.x1, x + dx].min, [turned.y1, y + dy].min)
           .with_words(turned.words)
      end

      # How far the pictures of the clock part +node+ (a Word or Frames) get
      # from the centre of its room: for a word, the formulas of
      # Motion.word_reach from its child, as Motion#room_reach works it out
      # from the motion; for frames, half its room's diagonal.
      def reach_of(node)
        room = node.room
        return nil unless room

        Memo.recall(:reach, node) do
          found =
            if node.is_a?(Word)
              b = node.child.box(IDENTITY)
              r = b && Motion.reach_about(node.child, b)
              r && Motion.word_reach(node.is, node.params, b, r, room, node.peak ? node.peak / node.every : 1.0)
            end
          Motion.capped_reach(found, room)
        end
      end

      # What Clock.of notes about its nodes, by +kind+ (an identity Hash):
      #   :owners   the Motion a Word or Frames comes from
      #   :peaks    the seconds a value runs a part to (its farthest point)
      #   :d1       the Reacts that are motions (D1), not 0.3's Reactions
      #   :holes    a Frames part's HoleArt
      #   :guessed  a Frames part whose room a preview guessed (Clock.of's
      #             guesses)
      #   :looked   a Frames part with a frame that looks inside a moving
      #             part (Builder#told), or that may (Builder#may_look?)
      #   :groups   is a Frames part a group in one of its frames? (Clock.
      #             many?)
      #   :changed  a Frames part's parts changed from it (Clock.each_frame)
      #   :keys     a frames part's key and how it was changed => the new
      #             key (Clock.same_key)
      #   :films    such a key => the Film of the parts that share it
      #   :builder  under :now, the Builder at work: it makes a ValuePart met
      #             in a frame (see Clock.holes)
      #   :apart    a reacting picture whose reacts are further in
      #             (Builder#one_part) => that picture
      #   :holed    what Clock.holes made of a reacting picture or a
      #             ValuePart: one met in every frame stays one part
      #   :split    a Word => its pictures, each with what moves it (Clock.split)
      #   :traced   the picture of a trail => colours => it in them
      #   (values.rb: :live_parts, :dressed, :value_keys, :known)
      # Outside Clock.of, a new empty Hash (nothing is kept).
      def note(kind) = Thread.current[NOTE]&.[](kind) || {}.compare_by_identity

      # +made+ (made from +from+ by with) with +from+'s notes: what it still
      # is, not what was made from it (:changed, :holed).
      def noted(made, from)
        notes = Thread.current[NOTE]
        return made unless notes && !made.equal?(from)

        CARRIED.each { |kind| notes[kind][made] = notes[kind][from] if notes[kind].key?(from) }
        made
      end

      def d1?(react) = note(:d1).key?(react)

      def paint(node, colors, all, seen)
        return Asobi.paint(node, colors) unless all

        seen ? Asobi.paint_all(node, colors, seen) : Asobi.paint_all(node, colors)
      end

      # A word made again with its room worked out from its child (the
      # formulas of Motion.word_room).
      def reroom(word)
        b = word.child.box(IDENTITY)
        word.with(room: b && Motion.word_room(word.is, word.params, b, word.child))
      end

      # A shift_color word whose colour a word outside it painted over is
      # left out (nothing it moves is drawn in its colour any more).
      def shifted(word, inner)
        word.is == "shift_color" && !shift?(inner) ? inner : word.with(child: inner)
      end

      # Does +node+ draw anything in the colour of a shift_color around it?
      def shift?(node)
        case node
        when Transformed, Shared, Tiling then shift?(node.art)
        when Styled then shifty?(node.style) || shift?(node.art)
        when Many then shifty?(node.style) || node.layers.any? { shift?(_1) }
        when Word then node.is != "shift_color" && shift?(node.child)
        when Later, React then shift?(node.child)
        when Frames then shift?(node.frame.call(0, node.count)) || (node.child ? shift?(node.child) : false)
        when HoleArt then node.children.any? { shift?(_1) }
        when ValuePart then shift?(node.motion.sample)
        else false
        end
      end

      def shifty?(style) = style[:fill] == SHIFT || style[:stroke] == SHIFT

      # What a restyle does to the opacity: :keep, [:set, value],
      # [:times, factor], or nil when it is none of these.
      def opacity_kind(edit)
        half = edit.call({ opacity: 0.5 })[:opacity]
        quarter = edit.call({ opacity: 0.25 })[:opacity]
        none = edit.call({})[:opacity]
        return :keep if half == 0.5 && quarter == 0.25 && none.nil?
        return [:set, none] if !none.nil? && half == none && quarter == none
        return nil unless [half, quarter, none].all?(Numeric)
        return nil unless (half - 0.5 * none).abs < 1e-6 && (quarter - 0.25 * none).abs < 1e-6

        [:times, none]
      end

      # +edit+ without what it does to the opacity.
      def without_opacity(edit)
        lambda do |style|
          out = edit.call(style)
          style.key?(:opacity) ? out.merge(opacity: style[:opacity]) : out.except(:opacity)
        end
      end

      # The style a restyle of +node+ changes (0.3's Asobi.restyle): {} when
      # it wraps the picture, nil when frames decide.
      def target_style(node)
        case node
        when Transformed then target_style(node.art)
        when Styled then Style.effects_only?(node.style) ? target_style(node.art) : node.style
        when Many then node.style
        when Word
          inner = target_style(node.child)
          inner && (SEE_THROUGH.include?(node.is) ? inner.merge(opacity: :clock) : inner)
        when Later then target_style(node.child)
        when React then d1?(node) ? target_style(node.child) : {}
        when ValuePart then node.bare? ? {} : target_style(node.motion.sample)
        when Frames, Hole, HoleArt then nil
        else {}
        end
      end

      # Is wrapping +child+ in +probe+ the picture +edit+ makes of it? Yes
      # when the style +edit+ changes has none of its keys and +edit+ only
      # adds them. (+worn+: the look it is wrapped in already.)
      def wraps?(child, probe, edit, worn = Style::NONE)
        style = target_style(child)
        style && (probe.keys & (style.keys - [:effects])).empty? && edit.call(style.merge(worn)) == style.merge(probe)
      end

      # Does a turn (spin, sway) of +node+ spread a gradient in it again?
      # 0.3 turned a group by turning each picture in it, and spread the
      # group's gradient over the box of the turned pictures (or the turned
      # box of its room) at every moment: a sheet the turn stretches, which
      # a word that turns its child as it is cannot draw (the word is then
      # Unexpressible: frames of 0.3's pictures). A gradient on one picture,
      # or inside a picture that is moved as one (moved, with effects, a
      # reacting picture ...), turns with it, as in a word. So does a
      # radial gradient on still round pictures (a box of the same size
      # around the same centre at every turn, within ROUND).
      def respread?(node, stretch: false)
        case node
        when Many then turned_sheet?(node, stretch) || node.layers.any? { respread?(_1, stretch:) }
        when Word, Later then respread?(node.child, stretch:)
        when React then d1?(node) && respread?(node.child, stretch:)
        when Frames then [node.child, node.frame.call(0, node.count)].any? { _1 && respread?(_1, stretch:) }
        when HoleArt then node.children.any? { respread?(_1, stretch:) }
        when Room, Shared then respread?(node.art, stretch:)
        # a moving part's picture at a moment is turned inside, as a group
        when Transformed, Styled then node.art.is_a?(Ticking) && respread?(node.art, stretch:)
        else false
        end
      end

      # A pulse that stretches (height:) or grows from a point other than
      # the centre of each picture of a one_by_one group (from:).
      def off_centre?(plan)
        plan.is == :pulse && (plan.params.key?(:height) || (plan.params.key?(:from) && plan.params[:from] != :center))
      end

      # Is the look +style+ of a group the same while the words +plans+ move
      # it? (A gradient or a shadow turns with it, a glow grows with it.)
      def stays?(style, plans)
        return false if style.key?(:spread) || style.values.any?(Gradient)

        effects = style.fetch(:effects, {})
        effects.empty? || (plans.none? { _1.is == :pulse } && (effects.map(&:first) - %i[glow blur]).empty?)
      end

      # A gradient on +group+ that a turn spreads again: a linear one always
      # stretches (its length goes across the turned box), a radial one
      # unless the pictures are still and round. Stretched more one way
      # than the other (+stretch+: a pulse with height:), any gradient.
      def turned_sheet?(group, stretch = false)
        gradients = group.style.values_at(:fill, :stroke).grep(Gradient)
        return false if gradients.empty?
        return true if stretch || gradients.any? { !_1.around } || group.style.key?(:spread) || moving?(group)

        box = Box.union(group.items.map { _1.box(IDENTITY) })
        return false unless box

        size = [box.width, box.height].max
        ROUND_TURNS.any? do |a|
          m = Affine.rotate(a)
          turned = Box.union(group.items.map { _1.box(m) })
          x, y = m.apply(box.cx, box.cy)
          ([turned.width, turned.height].max - size).abs > ROUND * size || Math.hypot(turned.cx - x, turned.cy - y) > ROUND * size / 2
        end
      end

      # Does +node+ hold a clock part, or a moving part's stand-in?
      def moving?(node)
        case node
        when Ticking, Room, Reaction then true
        when Many then node.layers.any? { moving?(_1) }
        when Transformed, Styled, Shared, Tiling then moving?(node.art)
        else false
        end
      end

      # Does +node+ hold frames, or a part that becomes frames (a value's)?
      def frames?(node)
        case node
        when Frames, ValuePart then true
        when Word, Later, React then frames?(node.child)
        when HoleArt then node.children.any? { frames?(_1) }
        when Many then node.layers.any? { frames?(_1) }
        when Room, Transformed, Styled, Shared, Tiling then frames?(node.art)
        else false
        end
      end

      # guessed?, with the frames parts whose rooms were guessed, and what
      # was looked at already (a shared picture may be met many times).
      def holds_guess?(node, guessed, seen)
        return false if seen.key?(node)

        seen[node] = true
        case node
        when Frames then guessed.key?(node) || (!node.child.nil? && holds_guess?(node.child, guessed, seen))
        when Word, Later, React then holds_guess?(node.child, guessed, seen)
        when HoleArt then node.children.any? { holds_guess?(_1, guessed, seen) }
        when ValuePart then holds_guess?(node.motion.base, guessed, seen)
        when Room, Transformed, Shared, Tiling then holds_guess?(node.art, guessed, seen)
        when Many, Styled
          window = node.style[:effects]&.[](:clip)
          return true if window && holds_guess?(window, guessed, seen)

          node.is_a?(Many) ? node.layers.any? { holds_guess?(_1, guessed, seen) } : holds_guess?(node.art, guessed, seen)
        else false
        end
      end

      # 0.3's Effects.strip, through clock parts.
      def strip(node, key)
        case node
        when Transformed
          inner = strip(node.art, key)
          inner.equal?(node.art) ? node : Transformed.new(inner, node.matrix)
        when Styled
          effects = node.style[:effects]
          strip(node.art, key) if node.art.is_a?(HoleArt) # (what is in it may have it)
          return node unless effects

          inner = strip(node.art, key)
          rest = effects.reject { |k, _| k == key }
          return node if inner.equal?(node.art) && rest.size == effects.size

          style = rest.empty? ? node.style.except(:effects) : node.style.merge(effects: rest.freeze)
          style.empty? ? inner : Styled.new(inner, style)
        when Many # (its own, as Asobi.affect puts the new one in its place)
          return node unless (effects = node.style[:effects])&.key?(key)

          rest = effects.reject { |k, _| k == key }
          Many.new(node.items, rest.empty? ? node.style.except(:effects) : node.style.merge(effects: rest.freeze))
        when Ticking, Room then node.stripped(key)
        else node
        end
      end

      # The child of a fade with from: or of a flash, which replace the
      # opacity: its own opacity, where 0.3 replaced it, taken off.
      def strip_opacity(node)
        case node
        when Transformed
          inner = strip_opacity(node.art)
          inner.equal?(node.art) ? node : Transformed.new(inner, node.matrix)
        when Styled
          if Style.effects_only?(node.style)
            inner = strip_opacity(node.art)
            inner.equal?(node.art) ? node : Styled.new(inner, node.style)
          elsif node.style.key?(:opacity)
            rest = node.style.except(:opacity)
            rest.empty? ? node.art : Styled.new(node.art, rest)
          else
            strip_opacity(node.art) if node.art.is_a?(HoleArt) # (what is in it may have one)
            node
          end
        when Many then node.style.key?(:opacity) ? Many.new(node.items, node.style.except(:opacity)) : node
        when Word
          return strip_opacity(node.child) if SEE_THROUGH.include?(node.is) # replaced: the word does nothing

          inner = strip_opacity(node.child)
          inner.equal?(node.child) ? node : node.with(child: inner)
        when Later then node.with(child: strip_opacity(node.child))
        when React then d1?(node) ? node.with(child: strip_opacity(node.child)) : node
        when Frames then each_frame(node, same: [:strip_opacity]) { strip_opacity(_1) }
        when ValuePart, Room then node.stripped(:opacity)
        when HoleArt then node.unfaded
        else node
        end
      end

      # Is 0.3's picture of +node+ a group (a Many) at some moment? (A look
      # on a group was a look of the group.)
      def many?(node)
        case node
        when Many then true
        when Transformed, Styled then many?(node.art)
        when Word, Later then many?(node.child)
        when React then d1?(node) && many?(node.child)
        when Frames
          known = note(:groups)
          known.fetch(node) { known[node] = (0...node.count).any? { |i| group_at?(node, i) } }
        when HoleArt then node.children.any? { many?(_1) } # a hole cannot be split
        when ValuePart then node.group?
        else false
        end
      end

      # Is there a part in +node+ that follows a value? (Of frames: in the first.)
      def valued?(node)
        case node
        when Many then node.items.any? { valued?(_1) }
        when HoleArt then node.children.any? { valued?(_1) }
        when Transformed, Styled, Room then valued?(node.art)
        when Word, Later, React then valued?(node.child)
        when Frames then valued?(node.frame.call(0, node.count))
        else node.is_a?(ValuePart)
        end
      end

      # (One picture that is away for a while, t > 0.5 ? c.repeat(0) : c, is no
      # group: a hole draws nothing there either.)
      def group_at?(node, i)
        picture = node.frame.call(i, node.count)
        many?(picture) && (i.zero? || !nothing?(picture))
      end

      # Is it a group with no picture in it?
      def nothing?(node)
        case node
        when Many then node.layers.all? { nothing?(_1) }
        when Transformed, Styled then nothing?(node.art)
        else false
        end
      end

      # The pictures of a group that moves as one, each with what moves it,
      # and the group's style: [items, style], or nil. A motion word on a
      # group moves each of its pictures alike (0.3's transform went into
      # every picture); a shift_color paints the group, so each picture
      # takes the colour in a group of its own. (A word that a value moves is
      # the same one at every place of it, and asked at each: it is split once.)
      def split(node)
        case node
        when Many then [node.items, node.style]
        when Transformed
          inner = split(node.art)
          inner && [inner.first.map { Asobi.transform(_1, node.matrix) }, Style.transform(inner.last, node.matrix)]
        when Word
          known = note(:split)
          known.fetch(node) { known[node] = split_word(node) }
        when ValuePart then node.group? ? split(node.many) : nil
        end
      end

      def split_word(word)
        return nil unless MOVING.include?(word.is) || word.is == "shift_color"

        inner = split(word.child)
        return nil unless inner

        items, style = inner
        if word.is == "shift_color"
          key = %i[fill stroke].find { style[_1] == SHIFT }
          return nil unless key

          [items.map { reroom(word.with(child: Many.new([_1], { key => SHIFT }))) }, style.except(key)]
        else
          # the group's own effects or gradient would move with it
          return nil if style.key?(:effects) || style.key?(:spread) || style.values.any?(Gradient)

          [items.map { reroom(word.with(child: _1)) }, style]
        end
      end

      # +node+ with every frame changed by the block (and +changes+). Of
      # frames that may fail (of a moving picture: Builder#live_frames) the
      # first is made now, so a step that cannot be kept fails here (see
      # Builder#tried); +measure+: the frames may have
      # grown, so the room is measured again. Parts that shared a table (a
      # key) share a new one only when they are changed the same way
      # (+same+, a value that says how; nil: the part gets a table of its
      # own), so one colour each (colored(:red, :blue)) does not draw every
      # part in the first. Outside frames, the same part changed the same
      # way again is the same new part (a group's block runs again for each
      # copy of the group, and the copies then share their frames:
      # Clock.merge).
      def each_frame(node, measure: false, same: nil, **changes, &change)
        return frames_changed(node, measure, same, changes, &change) unless same && changes.empty? && !framing?

        (note(:changed)[node] ||= {})[[measure, same]] ||= frames_changed(node, measure, same, changes, &change)
      end

      def frames_changed(node, measure, same, changes, &change)
        key = node.key && same && same_key(node.key, same)
        film = film_of(key) { Changed.new(node, measure, &change) }
        made = node.with(frame: film, key:, **changes)
        note(:builder)[:now]&.tried_as(film, node.frame.fails) if (made.child || node.frame.fails) && film.fails.nil?
        return made unless measure

        film.run if film.looks? && Room.watched? # (see Builder#told)
        # (the film first: the frames it changes tell their boxes as it makes them)
        made.with(room: Late.new([film, node.measured]) { Box.union([film.box, node.room].reverse) })
      end

      # The film of the parts that share +key+ (nil: of one part), made by
      # the block the first time.
      def film_of(key) = key ? note(:films)[key] ||= yield : yield

      # The key of the parts that shared +key+'s table and were all changed
      # +same+ way: one new key for each way.
      def same_key(key, same) = (note(:keys)[key] ||= {})[same] ||= Object.new

      # How many frames a frames part of +every+ seconds has: 60 a second,
      # at most 3,600.
      def count_for(every) = (every * 60).round.clamp(1, 3600)

      # Clock::Hole for every HoleArt in +node+, and a react for every
      # ValuePart (the last step of Clock.of).
      def holes(node, seen = {}.compare_by_identity)
        seen.fetch(node) do
          seen[node] =
            case node
            when HoleArt then Hole.new(children: node.children)
            when ValuePart
              note(:holed)[node] ||= holes(note(:builder)[:now].value_part(node), seen)
            when React
              note(:holed)[node] ||= note(:apart).key?(node) ? holes(note(:apart)[node], seen) : node.with(child: holes(node.child, seen))
            when Frames
              check(node)
              node.with(child: node.child && holes(node.child, seen), frame: Settled.holed(node.frame))
            when Word, Later then node.with(child: holes(node.child, seen))
            when Hole then node
            else map(node) { holes(_1, seen) }
            end
        end
      end

      # Every frame of +node+ made, when one of them may be one that cannot
      # be kept (Builder#tried). A preview shows the first only, and has
      # made that one: it looks at the others only for a room.
      def check(node)
        return if node.frame.fails.nil? || (Thread.current[GUESSING] && !node.measured.is_a?(Pending))

        node.frame.run
      end

      # Is holes(+node+) +node+ itself (nothing in it that holes makes
      # again)? Most frames are plain pictures: asked this way, a frame
      # costs no Hash and no new node (led_wall: 244,800 frames).
      def holeless?(node)
        case node
        when HoleArt, Frames, Word, Later, React, ValuePart then false
        when Many then node.layers.all? { holeless?(_1) } && holeless_window?(node.style)
        when Styled then holeless?(node.art) && holeless_window?(node.style)
        when Transformed, Shared, Tiling then holeless?(node.art)
        else true
        end
      end

      def holeless_window?(style)
        window = style[:effects]&.[](:clip)
        !window.is_a?(Node) || holeless?(window)
      end

      # 型紙とまとめ: frames parts side by side in a group (only moves and
      # looks between), with the same every (both in beats, or neither),
      # delay, count and value and no hole, become one frames part whose frame i holds each one's frame i.
      # A copy is not drawn into frames again: a run never holds the same
      # part twice, and runs that are copies of one another (the same parts
      # in the same order, each copy under its own move, turn or size, as
      # bars.scale(2.4) is of bars) share one frames part (Merge).
      def merge(node)
        first = Merge.new
        merged = first.merge(node)
        copies = first.copies
        copies.empty? ? merged : Merge.new(copies).merge(node)
      end

      # One frames part for +run+ (Merge#group): its frame i holds each
      # one's frame i, with the moves and looks around it.
      def merged_frames(run)
        first = run.first
        first = first.is_a?(Many) ? first.items.first : first.art until first.is_a?(Frames)
        frame = Joined.new { |&picture| run.map { |item| rewrap(item, &picture) } }
        Frames.new(every: first.every, delay: first.delay, room: joined_room(run) { run.map { _1.box(IDENTITY) } }, child: nil,
                   count: first.count, frame:, value: first.value, key: nil, beats: first.beats)
      end

      # The room of the frames parts in +items+ together, the block their
      # boxes. (A window around one may leave nothing of it.)
      def joined_room(items, &boxes)
        windows = false
        parts = items.map do |item|
          until item.is_a?(Frames)
            windows ||= item.is_a?(Styled) && item.style.key?(:effects)
            item = item.is_a?(Many) ? item.items.first : item.art
          end
          item.measured
        end
        Late.new(parts, any: !windows) { Box.union(boxes.call) }
      end

      def rewrap(node, &picture)
        case node
        when Frames then picture.call(node)
        when Transformed then Asobi.transform(rewrap(node.art, &picture), node.matrix)
        when Styled then Styled.new(rewrap(node.art, &picture), node.style)
        when Many then rewrap(node.items.first, &picture)
        end
      end

      # +node+ (a picture of asobi's own nodes) with each picture just inside
      # it changed by the block; the same node when nothing changed. A
      # clip's window counts as inside.
      def map(node)
        case node
        when Many
          items = node.change_items { yield _1 }
          style = map_style(node.style) { yield _1 }
          same = style.equal?(node.style) && items.each_with_index.all? { |item, i| item.equal?(node.items[i]) }
          same ? node : Many.new(items, style)
        when Transformed
          art = yield node.art
          art.equal?(node.art) ? node : Transformed.new(art, node.matrix)
        when Styled
          art = yield node.art
          style = map_style(node.style) { yield _1 }
          art.equal?(node.art) && style.equal?(node.style) ? node : Styled.new(art, style)
        when Shared
          art = yield node.art
          art.equal?(node.art) ? node : node.class.new(art)
        when Tiling
          art = yield node.art
          art.equal?(node.art) ? node : Tiling.new(art)
        else node
        end
      end

      def map_style(style)
        window = style[:effects]&.[](:clip)
        return style unless window.is_a?(Node)

        changed = yield window
        changed.equal?(window) ? style : style.merge(effects: style[:effects].merge(clip: changed).freeze)
      end

      # The first clock parts met going down from +node+ (through groups,
      # moves, looks, later, shared pictures and tiles, not into another
      # React), each changed by the block: the parts a React moves (D1).
      def first_met(node, seen = {}.compare_by_identity, &change)
        seen.fetch(node) do
          seen[node] =
            case node
            when Word, Frames then change.call(node)
            when Later then node.with(child: first_met(node.child, seen, &change))
            when React, Hole, HoleArt then node
            else map(node) { first_met(_1, seen, &change) }
            end
        end
      end
    end

    # Clock.merge's walk over a tree, from the inside out. The first walk
    # merges as ever and notes the runs it merged. Where some are copies of
    # one another, a second walk (+copies+: the first walk's #copies) makes
    # each of them the same frames part under the copy's own transform, so
    # its frames are made, written and drawn from once.
    class Merge
      # Runs that are copies of one another: the transforms that place each
      # of their parts in the frames part they share (the first part's own
      # transform taken off), how many runs, and that part once it is made.
      Copies = Struct.new(:matrices, :runs, :frames)

      def initialize(copies = nil)
        @copies = copies
        @seen = {}.compare_by_identity
        @runs = Hash.new { |table, key| table[key] = [] } # key => [[transforms, plain], ...] (the first walk)
        @shared = {}.compare_by_identity # the shared frames parts made: not merged again
        @runs_of = {}.compare_by_identity # a merged frames part => the parts it was merged from
      end

      def merge(node)
        # a deep group (Many#deep?) from the inside out: each finds the one in it merged already
        if node.is_a?(Many) && node.deep? && node.items.any? { Many.plain?(_1) && !@seen.key?(_1) }
          Many.inside_out(node.items, @seen) { merge(_1) }
        end
        @seen.fetch(node) do
          @seen[node] =
            case node
            when Many then group(node)
            when Word, Later, React then node.with(child: merge(node.child))
            when Frames, Hole then node
            else Clock.map(node) { merge(_1) }
            end
        end
      end

      # The runs the first walk merged that have copies: key => [Copies,
      # ...] (a key's runs grouped by their transforms). The shared part
      # takes the transforms of a run with none of its own around it when
      # there is one: it is then that run's merged part, number for number.
      def copies
        found = {}
        @runs.each do |key, runs|
          groups = []
          runs.each do |matrices, plain|
            group = groups.find { Merge.same?(_1.matrices, matrices) }
            next groups << Copies.new(matrices, 1, nil) unless group

            group.runs += 1
            group.matrices = matrices if plain
          end
          groups.select! { _1.runs > 1 }
          found[key] = groups unless groups.empty?
        end
        found
      end

      # A run's item as [the part inside, the transform around it]: its
      # moves taken off (through groups of one).
      def self.unwrapped(item)
        matrix = IDENTITY
        loop do
          case item
          when Transformed
            matrix *= item.matrix
            item = item.art
          when Many
            break unless item.size == 1 && item.style.empty?

            item = item.items.first
          else break
          end
        end
        [item, matrix]
      end

      # The transform that undoes +m+; nil when none does (flat).
      def self.undo(m)
        det = (m.a * m.d) - (m.b * m.c)
        return nil if det.abs < 1e-12

        a = m.d / det
        b = -m.b / det
        c = -m.c / det
        d = m.a / det
        Affine.new(a, b, c, d, -((a * m.e) + (c * m.f)), -((b * m.e) + (d * m.f)))
      end

      # The same transforms, but for rounding?
      def self.same?(ms, ns)
        ms.size == ns.size && ms.each_with_index.all? do |m, k|
          m.to_h.all? { |name, x| (x - (y = ns[k].public_send(name))).abs <= 1e-9 * [1.0, x.abs, y.abs].max }
        end
      end

      private

      def group(many)
        items = many.items.map { merge(_1) }
        runs = runs_of(items)
        if runs.none? { _1.size > 1 }
          same = items.each_with_index.all? { |item, i| item.equal?(many.items[i]) }
          return same ? many : Many.new(items, many.style)
        end

        merged = runs.flat_map { |run| run.size > 1 ? [merged(run)] : run }
        merged.size == 1 && many.style.empty? ? merged.first : Many.new(merged, many.style)
      end

      # +items+ cut into runs: side by side with the same frames key, and
      # never the same part twice (a copy starts a run of its own).
      def runs_of(items)
        runs = []
        last = parts = nil
        items.each do |item|
          key = frames_key(item)
          part = key && Merge.unwrapped(item).first
          if key && key == last && !parts.key?(part)
            runs.last << item
          else
            runs << [item]
            parts = {}.compare_by_identity
          end
          parts[part] = true if key
          last = key
        end
        runs
      end

      def frames_key(node)
        case node
        when Frames then node.child.nil? && !@shared.key?(node) ? times_of(node) : nil
        when Transformed, Styled then frames_key(node.art)
        when Many then node.size == 1 && node.style.empty? ? frames_key(node.items.first) : nil
        end
      end

      def times_of(frames) = [frames.every, frames.beats.nil?, frames.delay, frames.count, frames.value]

      # One frames part for +run+. A copy is the shared frames part under
      # the copy's own transform (the first part's).
      def merged(run)
        parts = run.map { Merge.unwrapped(_1) }
        outer = parts.first.last
        undo = Merge.undo(outer)
        return frames_of(run) unless undo

        plain = outer.identity?
        matrices = parts.map { |_, matrix| plain ? matrix : undo * matrix }
        first = run.first
        first = first.is_a?(Many) ? first.items.first : first.art until first.is_a?(Frames)
        key = [*times_of(first), *parts.map { _1.first.object_id }]
        unless @copies
          @runs[key] << [matrices, plain]
          return frames_of(run)
        end

        copies = @copies[key]&.find { Merge.same?(_1.matrices, matrices) }
        return frames_of(run) unless copies

        copies.frames ||= shared(first, parts.map(&:first), copies.matrices)
        Asobi.transform(copies.frames, outer)
      end

      # One frames part for +run+. A part of it that was merged itself (from
      # a group in this group) gives the parts it was merged from: a frame
      # of a + b + c ... then draws them all at once, not one merged part
      # inside another for each + (see Many#deep?).
      def frames_of(run)
        parts = run.flat_map { @runs_of[_1] || [_1] }
        made = Clock.merged_frames(parts)
        @runs_of[made] = parts
        made
      end

      # The frames part copies share: frame i holds each part's frame i,
      # placed by +matrices+.
      def shared(first, parts, matrices)
        frame = Joined.new do |&picture|
          parts.each_with_index.map do |part, k|
            made = Clock.rewrap(part, &picture)
            matrices[k].identity? ? made : Asobi.transform(made, matrices[k])
          end
        end
        room = Clock.joined_room(parts) { parts.each_with_index.map { |part, k| part.box(matrices[k]) } }
        made = SharedFrames.new(pieces: parts.zip(matrices), every: first.every, delay: first.delay, room:, child: nil,
                                count: first.count, frame:, value: first.value, key: nil, beats: first.beats)
        @shared[made] = true
        made
      end
    end

    # Clock.of's work: each motion of a picture made into clock parts once.
    class Builder
      # The most parts that follow a value in the frames of a group that is
      # clicked (by_room): sixteen bars, for a second; they take about that long.
      MOST_CLICKED_PARTS = 1_000

      def initialize
        @trees = {}.compare_by_identity
        @stills = {}.compare_by_identity
        @values = {}.compare_by_identity # a ValuePart => its react (value_part)
        @baked = {}.compare_by_identity # the motions a frame of which could not be kept (see tried)
        @apart = {}.compare_by_identity # and the one_by_ones that share no table for that
        @away = {}.compare_by_identity # and the ones whose blocks go around the origin, too (see frames_around)
        @roomed = {}.compare_by_identity # and the one_by_ones that grow from the points of their rooms (see by_room)
        @anchors = {}.compare_by_identity # the point such a block goes around, or nil
        @around = {}.compare_by_identity # and its film for each part, wherever that stands
        @own = {}.compare_by_identity # the films of own_frames, for each part
        @looked_at = {}.compare_by_identity # the pictures made to find such a point, for the part
        @looking = false # is there such a point in this picture? (see watched)
        @look = -> { @looking = true }
        @holes = {}.compare_by_identity # a hole that can be filled => its motion
        @filled = {}.compare_by_identity # the motions whose frames have the picture itself, not a hole (see live_frames)
        @known = {}.compare_by_identity # was the room of a motion known when this build met it?
        @otherwise = nil # what to do when a frame made now cannot be kept
        @unsure = [] # the films a later frame of which may be one
      end

      # (Again without the parts a frame of which could not be kept, and
      # without the rooms measured on the way.)
      def tree(thing)
        @given_up = given_up
        made = thing.is_a?(Motion) ? motion(thing) : still(Asobi.art(thing))
        Clock.merge(Clock.holes(made))
      rescue Unkept
        raise unless again?

        [@trees, @stills, @values, @holes, Clock.note(:holed), @unsure].each(&:clear)
        @known.each { |motion, known| motion.forget_room unless known }
        retry
      end

      # Is there more that cannot be kept than when the tree was begun?
      def again? = given_up > @given_up

      # A step cannot go around +hole+: the tree is made again with the
      # picture itself there (Unkept), when it can be (see live_frames).
      def fill(hole)
        return unless (motion = @holes[hole])

        motion.measured_by(nil)
        @filled[motion] = true
        raise Unkept
      end

      # +motion+ as clock parts, or, where that cannot be kept, as frames.
      def motion(motion)
        @known[motion] = motion.room_known? unless @known.key?(motion)
        remembered(@trees, motion) { @baked.key?(motion) ? again(motion) : kept(motion) }
      end

      # The first frame of +film+ made now: a step that cannot be kept fails
      # there most of the time (Unexpressible). When it fails in a later
      # frame (Clock.check asks for them all), +otherwise+ says what is not
      # to be kept, and the tree is made again (Unkept). Inside a frame, they
      # are all made now.
      def tried(film, otherwise = @otherwise)
        return film.run if otherwise.nil? || Clock.framing?

        film.call(0, film.count)
        film.fails = otherwise
        @unsure << film
      end

      # tried, for the frames of a film that has +fails+, changed. Those that
      # are only looked at (watched) can be kept: the ones that the picture
      # has in the end are made for that (Clock.check), and no others.
      def tried_as(film, fails) = @look.equal?(fails) ? film.fails = fails : tried(film)

      # A still picture with its reacting parts (0.3's Reactions) as Reacts,
      # and the moving parts a block was given as their clock parts. What is
      # changed is remembered (a reaction met again is the same React); a
      # picture with nothing to change is not, so the pictures of frames
      # made after Clock.of has answered are not all kept. +resolved+: the
      # picture holds no Room (it comes from Motion#at, or from inside a
      # picture already resolved), so it is not walked through again.
      def still(node, resolved: false)
        node = Room.resolve(node) unless resolved
        case node
        when ValuePart then checked(node)
        when Ticking then node
        when Reaction then remembered(@stills, node) { react_of(node) }
        else
          return node unless Kaleidoscope.reacting?(node)

          remembered(@stills, node) { Clock.map(node) { still(_1, resolved: true) } }
        end
      end

      private

      def given_up = @baked.size + @apart.size + @away.size + @filled.size + @roomed.size + (@looking ? 1 : 0)

      # (When it cannot be, that may be for a part of it that cannot be kept
      # itself, as a later frame of that part says: Unkept then. A preview
      # does not ask.)
      def kept(motion)
        outer = @otherwise
        unsure = @unsure.size
        @otherwise = -> { @baked[motion] = true }
        build(motion)
      rescue Unexpressible
        @unsure.drop(unsure).each(&:run) unless Clock.guessing?
        bake(motion)
      ensure
        @otherwise = outer
      end

      # +motion+ as frames from the start, as it could not be kept. What it
      # moves is made all the same when someone watches: a look inside a
      # moving part, taken on the way, counts for the words around both
      # (as when it was tried).
      def again(motion)
        plan = motion.plan
        motion(plan.source) if Room.watched? && !plan.is_a?(Motion::Plan::Combine) && plan.source.is_a?(Motion)
        bake(motion)
      end

      # What +table+ holds for +key+, made by the block the first time. The
      # frames of a frames part are in the reel as they are, so a frame
      # never holds a room a preview guessed (Guessed: the preview is made
      # again with the real rooms). Only the same motion or reacting
      # picture met first outside every frame, then inside one, could take
      # one there.
      def remembered(table, key)
        return table[key] = yield unless table.key?(key)

        found = table[key]
        raise Guessed if Clock.framing? && Clock.guessed?(found)

        found
      end

      def build(motion)
        case (plan = motion.plan)
        when Motion::Plan::Word then plan.stagger ? staggered_word(motion, plan) : word(motion, plan)
        when Motion::Plan::Frames then frames(motion, plan)
        when Motion::Plan::Combine then combine(motion, plan)
        when Motion::Plan::Trail then trail(motion, plan)
        when Motion::Plan::React then react(motion, plan)
        else bake(motion)
        end
      end

      def own(node, motion, peak: nil)
        Clock.note(:owners)[node] = motion
        Clock.note(:peaks)[node] = peak if peak
        node
      end

      # --- words ---------------------------------------------------------------

      def word(motion, plan)
        source = plan.source
        word_on(motion, plan, source.is_a?(Motion) ? motion(source) : still(source), 0.0)
      end

      # The word of +plan+ on +child+, +delay+ seconds late. shift_color
      # paints its child with SHIFT; a fade with from: and a flash take the
      # child's own opacity off, as they replace it; a fade or a flash goes
      # inside the moves and effects around its child, where 0.3 put the
      # opacity. A pulse that grows from a point other than the origin is
      # moved there, pulsed and moved back (the reel's word has no point;
      # +alone+: one picture of a one_by_one group, on its own at the
      # origin, grows from its own point). A sway with an ease starts its
      # swings x*/2 of its loop early (Ease.sway), which the reel writes in
      # its delay.
      def word_on(motion, plan, child, delay, alone: false)
        params = plan.params
        point = nil
        case plan.is
        when :shift_color
          child = Clock.paint(child, [SHIFT], params[:all], nil)
          params = params.except(:all)
        when :flash then child = Clock.strip_opacity(child)
        when :fade then child = Clock.strip_opacity(child) if params.key?(:from)
        when :pulse
          point = alone ? Motion.anchor_point(params[:from]) { child.box(IDENTITY) } : params[:point]
          params = params.except(:from, :point)
          raise Unexpressible if params.key?(:height) && Clock.respread?(child, stretch: true) # 0.3 spread it again as it stretched
        when :sway
          delay = (delay + plan.every * (1 - Ease.half(params[:ease]) / 2)) % plan.every if params[:ease]
        end
        raise Unexpressible if TURNING.include?(plan.is.to_s) && Clock.respread?(child) # 0.3 spread it again as it turned
        child = Asobi.transform(child, Affine.translate(-point[0], -point[1])) if point
        node = Word.new(is: plan.is.to_s, every: plan.every, delay: delay.to_f, peak: nil, params:, child:, room: nil,
                        beats: plan.beats)
        own(node, motion, peak: plan.farthest && !plan.stagger ? plan.every * plan.farthest : nil)
        made = SEE_THROUGH.include?(node.is) ? sink(node) : Clock.reroom(node)
        point ? Asobi.transform(made, Affine.translate(*point)) : made
      end

      def sink(word)
        child = word.child
        case child
        when Transformed then Transformed.new(sink(word.with(child: child.art)), child.matrix)
        when Styled
          return Clock.reroom(word) unless Style.effects_only?(child.style)

          Styled.new(sink(word.with(child: child.art)), child.style)
        else Clock.reroom(word)
        end
      end

      # one_by_one on a still group: each picture does the word around the
      # centre of its box, its own delay later (0.3's rule).
      def staggered_word(motion, plan)
        source = plan.source
        return swapped(motion, plan) if source.is_a?(Motion)
        return word(motion, plan) unless source.is_a?(Many) && source.size > 1

        Many.new(staggered_items(motion, plan, source), source.style)
      end

      def staggered_items(motion, plan, group)
        unit = plan.stagger == :even ? plan.every / group.size : plan.stagger
        group.items.each_with_index.map do |item, i|
          box = item.box(IDENTITY)
          next word_on(motion, plan, still(item), i * unit, alone: true) unless box

          homed, back = Value.alone(item, Motion.pivot(plan.params)) unless @roomed.key?(motion)
          room = Motion.pulsed_room(item, *plan.params.values_at(:from, :to, :height)) if back && Motion.pivot(plan.params) != :center
          next back.call(Held.of(word_on(motion, plan, homed, i * unit, alone: true)), room) if back

          alone = still(Asobi.transform(item, Affine.translate(-box.cx, -box.cy)))
          Asobi.transform(word_on(motion, plan, alone, i * unit, alone: true), Affine.translate(box.cx, box.cy))
        end
      end

      # one_by_one on a moving group (the words on a still group): the
      # staggered word goes below the other words, around the centre of each
      # picture's box at rest (DESIGN: the same picture unless the inside
      # turns and is not symmetric about its centre). A reaction among them
      # (spin.pulse.when_pressed("a").bounce.one_by_one) stays around the
      # words it moves. A word that only moves its picture (bounce) goes
      # above those that turn or resize it, which would turn its way too.
      def swapped(motion, plan)
        chain = []
        bottom = plan.source
        while bottom.is_a?(Motion)
          inner = bottom.plan
          raise Unexpressible unless inner.is_a?(Motion::Plan::React) || (inner.is_a?(Motion::Plan::Word) && !inner.stagger)

          chain << bottom
          bottom = inner.source
        end
        bottom = Value.many(bottom) || bottom
        return word(motion, plan) unless bottom.is_a?(Many) && bottom.size > 1
        # at(t) measures each picture turned: a pulse that stretches, or
        # grows from a point other than its centre, comes out otherwise
        turning = chain.any? { _1.plan.is_a?(Motion::Plan::Word) && TURNING.include?(_1.plan.is.to_s) }
        raise Unexpressible if turning && Clock.off_centre?(plan)

        if chain.none? { _1.plan.is_a?(Motion::Plan::React) }
          pulses = chain.map(&:plan).select { _1.is == :pulse }
          return moved_last(motion, plan, chain, bottom) if SHIFTING.include?(plan.is.to_s) && (turning || pulses.any?)
          raise Unexpressible if TURNING.include?(plan.is.to_s) && pulses.any? { _1.params.key?(:height) } # turned, then stretched
        end

        node = Many.new(staggered_items(motion, plan, bottom), bottom.style)
        chain.reverse_each do |m|
          node = m.plan.is_a?(Motion::Plan::React) ? reacting(m.plan, node) || (raise Unexpressible) : word_on(m, m.plan, node, 0.0)
        end
        node
      end

      # Each picture of the group +bottom+ does the words of +chain+ (the last
      # first) that move it, then the staggered word of +plan+; the others, and
      # the look of the group, stay around them all.
      def moved_last(motion, plan, chain, bottom)
        moves, looks = chain.reverse.partition { MOVING.include?(_1.plan.is.to_s) }
        raise Unexpressible unless Clock.stays?(bottom.style, moves.map(&:plan))

        unit = plan.stagger == :even ? plan.every / bottom.size : plan.stagger
        items = bottom.items.each_with_index.map do |item, i|
          word_on(motion, plan, moves.reduce(still(item)) { |node, m| word_on(m, m.plan, node, 0.0) }, i * unit)
        end
        looks.reduce(Many.new(items, bottom.style)) { |node, m| word_on(m, m.plan, node, 0.0) }
      end

      # --- frames --------------------------------------------------------------

      def frames(motion, plan)
        return staggered_frames(motion, plan) if plan.stagger
        return live_frames(motion, plan) if plan.kind == :animate && plan.source.is_a?(Motion)

        return shown(motion, plan.every, beats: plan.beats) unless plan.kind == :animate && Value.whole(plan.source)
        carried = ValuePart.carried?(plan.source)
        return watched(motion, plan) unless carried || @looking || @otherwise.nil? || Clock.framing?

        frames_around(motion, plan, plan.source, :origin) ||
          (carried && @looked_at.key?(plan.source) ? own_frames(motion, plan, plan.source, 0.0) : shown(motion, plan.every, beats: plan.beats))
      end

      # As shown, until a frame of your block goes around a point that moves
      # with a value: then the tree is made again, and such points are looked
      # for before the frames are made (frames_around). Most blocks have
      # none, and run once for each frame that is shown.
      def watched(motion, plan)
        film = Watched.new(motion.film(plan.every), plan.every) do |picture|
          raise Unexpressible if Clock.building? && ValuePart.anchor_in(picture)
        end
        tried(film, @look)
        part(motion, Settled.new(film), plan.every, beats: plan.beats)
      end

      # 0.3's pictures of +motion+ over +every+ seconds, their reacting parts
      # as Reacts.
      def shown(motion, every, **) = part(motion, Settled.new(motion.film(every)), every, **)

      # A frames part of +every+ seconds (written as +beats+, when it is in
      # beats) whose frames are those of +film+. Its
      # room is the motion's (Motion#room) unless one is given, or a guess in
      # a preview (guess).
      def part(motion, film, every, beats: nil, room: nil, child: nil, delay: 0.0, key: nil, peak: nil)
        guess = guess(motion) unless room
        looked = told(motion) unless room || guess
        node = Frames.new(every: every.to_f, delay: delay.to_f, room: room || guess || motion.measured, child:,
                          count: Clock.count_for(every), frame: film, value: false, key:, beats:)
        Clock.note(:guessed)[node] = true if guess
        Clock.note(:looked)[node] = true if looked
        own(node, motion, peak:)
      end

      # Does a frame of +motion+ look inside a moving part (Room.baked!)?
      # Whoever watches for that is told of it once: when this build is the
      # first to measure the room. The frames that may be such ones are all
      # made for it, now.
      def told(motion)
        return false unless Room.watched?

        film = motion.measured
        film.run if film.is_a?(MotionFilm) && film.looks?
        return false unless motion.looked?

        Room.baked! unless @known[motion]
        true
      end

      # A preview shows only the first frame of each frames part, so while
      # guessing (see Clock.of) it does not wait for the room of +motion+
      # when that is still to be measured: it takes the boxes of a few of its
      # frames (Film#guess), never bigger, and not the room (which does not
      # measure those again). nil (take the room) when the guess sees
      # nothing: the room says whether the part is drawn at all.
      def guess(motion)
        room = motion.measured if Clock.guessing?
        room.guess if room.is_a?(Pending)
      end

      # Your block on a moving picture: frames on the block's own loop, with
      # the picture it got drawn by a hole on its own clock, when the block
      # (and what is put around these frames) only moves, turns, resizes or
      # wraps it. When a step changes what is in it (another colour on a
      # gold star), the hole says so (see fill), and every frame has the
      # moving picture itself, changed as a block of Motion.combine changes
      # it, still on its own clock: so a react around these frames moves
      # them and nothing below (D1). Not when that picture has frames of its
      # own, which each frame here would then have again. Else
      # Unexpressible: frames of 0.3's pictures.
      def live_frames(motion, plan)
        motion.measured_by(nil) # (a build before, a preview, may have left its film there)
        child, looked = Room.watching_bakes { motion(plan.source) }
        Room.baked! if looked
        hole = HoleArt.new(children: [child]) unless @filled.key?(motion)
        @holes[hole] = motion if hole && !Clock.frames?(child)
        given = Live.new(part: plan.source, art: hole || child)
        film = LiveFilm.new(motion, self, plan.every) { |t, at_end| block_at(motion, plan, given, t, at_end) }
        bake = @otherwise
        tried(film, lambda do
          motion.measured_by(nil)
          bake.call
        end)
        # (over a picture that looks inside a moving part, the room is that
        # of at(t)'s own pictures: MotionFilm)
        motion.measured_by(film) unless Clock.guessed?(child, Clock.note(:looked))
        node = part(motion, film, plan.every, beats: plan.beats, child: hole && child)
        Clock.note(:holes)[node] = hole if hole
        node
      end

      # The block's picture at +t+ (its own clock) with +given+.
      def block_at(motion, plan, given, t, at_end, alone: false)
        phase = at_end ? 1.0 : Motion.phase(t, plan.every)
        picture, baked = Room.watching_bakes do
          drawn(motion, alone:) { Motion.node_at(plan.effect.call(given, phase), t) }
        end
        raise Unexpressible if baked

        picture
      end

      # The block's answer at one moment, drawn from the motion's seed as
      # at(t) draws it. +alone+: for one picture of a one_by_one group,
      # which at(t) draws one after another from one seed, each going on
      # from where the last stopped; a block that draws random numbers (or
      # makes a motion, which takes a seed) there cannot be drawn picture by
      # picture (Unexpressible: 0.3's frames of the whole group).
      def drawn(motion, alone: false)
        Motion.quietly(motion.seed) do
          answer = yield
          raise Unexpressible if alone && Asobi::Random.calls.positive?

          answer
        end
      end

      # one_by_one of your block on a still group: one table of frames made
      # with a hole, which every picture's frames part shares (a key), each
      # with its own delay and its own picture in the hole. When the block
      # does more than move, turn, resize or wrap the hole, or measures it,
      # each picture has frames of its own.
      def staggered_frames(motion, plan)
        source = plan.source
        raise Unexpressible if source.is_a?(Motion)
        return shown(motion, plan.every, beats: plan.beats) unless source.is_a?(Many) && source.size > 1

        unit = plan.stagger == :even ? plan.every / source.size : plan.stagger
        boxes = source.items.map { _1.box(IDENTITY) }
        backs = {}
        alone = source.items.each_with_index.map do |item, i|
          next item unless boxes[i]

          homed, backs[i] = Value.alone(item)
          homed || Asobi.transform(item, Affine.translate(-boxes[i].cx, -boxes[i].cy))
        end
        shared = template(motion, plan, alone.map { still(_1) }) unless @apart.key?(motion)
        made = alone.each_with_index.map do |item, i|
          node = frames_around(motion, plan, source.items[i], :center, i * unit) unless shared
          next node if node

          node = shared ? shared.call(still(item), i * unit) : own_frames(motion, plan, item, i * unit)
          next backs[i].call(Held.of(node)) if backs[i]

          boxes[i] ? Asobi.transform(node, Affine.translate(boxes[i].cx, boxes[i].cy)) : node
        end
        Many.new(made, source.style)
      end

      def template(motion, plan, children)
        hole = HoleArt.new(children:)
        given = HoleLive.new(part: motion, art: hole)
        film = Film.new(plan.every, Clock.count_for(plan.every)) do |t, at_end|
          still(block_at(motion, plan, given, t, at_end, alone: true))
        end
        tried(film, -> { @apart[motion] = true })
        key = Object.new
        lambda do |child, delay|
          node = part(motion, film, plan.every, beats: plan.beats, room: film, child:, delay:, key:)
          Clock.note(:holes)[node] = hole
          node
        end
      rescue Unexpressible
        nil
      end

      # One picture's frames of your block, drawn whole (no hole): the same
      # ones for a part of a value that is there again.
      def own_frames(motion, plan, item, delay)
        return part(motion, film = own_film(motion, plan, item), plan.every, beats: plan.beats, room: film, delay:) unless item.is_a?(ValuePart)

        film, key = (@own[motion] ||= {}.compare_by_identity)[item] ||= [own_film(motion, plan, item), Object.new]
        part(motion, film, plan.every, beats: plan.beats, room: film, delay:, key:)
      end

      # The film of them. The block given to it, if any, changes the picture of each.
      def own_film(motion, plan, item, otherwise = @otherwise)
        looked = @looked_at.delete(item)
        film = Film.new(plan.every, Clock.count_for(plan.every)) do |t, at_end|
          made = (looked&.delete(t) unless at_end) || answer(motion, plan, item, t, at_end)
          still(block_given? ? yield(made) : made)
        end
        tried(film, otherwise)
        film
      end

      # What your block answers for one picture, +item+, at +t+.
      def answer(motion, plan, item, t, at_end = false)
        phase = at_end ? 1.0 : Motion.phase(t, plan.every)
        drawn(motion, alone: true) { Motion.node_at(plan.effect.call(item, phase), t) }
      end

      # The frames of your block on a part that follows a value (+item+), when
      # the block goes around a point of it that moves with the value
      # (one.scale(height: 1 + t, from: :bottom) of bars that get higher): the
      # part is held by that point, so only what the block does is in the
      # frames, and the point follows the value once, around them. When the
      # point stays put (the foot of bars that stand in a row), nothing has to
      # follow it. +home+: the point of the part that is at the origin for the
      # block. nil when the block goes around no such point, or around the
      # origin too.
      def frames_around(motion, plan, item, home, delay = 0.0)
        return if @away.key?(motion) || (part = Value.whole(item)).nil?

        given = part.also(ValuePart::Homed.new(anchor: home))
        anchor = @anchors.fetch(motion) { @anchors[motion] = anchor_of(motion, plan, given, item, home) } or return
        part, place = ValuePart.unplaced(part)
        film, rooms, key = (@around[motion] ||= {}.compare_by_identity)[part] ||= film_around(motion, plan, part, given, anchor)
        node = part(motion, film, plan.every, beats: plan.beats, room: film, delay:, key:)
        unless part.motion.steady?(anchor)
          node.room # (every frame is made for it)
          node = ValuePart.of(part.value, Held.of(node), ValuePart::Follow.new(part:, anchor:, way: 1)).fit(Box.union(rooms))
        end
        Asobi.transform(node, place)
      rescue Unexpressible
        @away[motion] = true
        nil
      end

      # The film of frames_around for +part+, the room each frame of it takes,
      # and the key all that play it share their frames by.
      def film_around(motion, plan, part, given, anchor)
        rooms = []
        steady = part.motion.steady?(anchor)
        held = steady ? part : Value.held(part, anchor)
        film = own_film(motion, plan, given, -> { @away[motion] = true }) do |made|
          rooms << ValuePart.at_home(made, part)&.box(IDENTITY) unless steady
          ValuePart.at_home(made, held) || raise(Unexpressible)
        end
        [film, rooms, Object.new]
      end

      # The first point your block goes around that moves with the value of
      # the part it is +given+, in any frame; nil when there is none. The
      # pictures looked at are those of the frames (own_film), so your block
      # runs once for each. At +home+ :origin (no one_by_one) it has had
      # +item+ already, where that shows what it goes around: those are the
      # pictures of the motion, each as if the part had been there instead,
      # where that can be told.
      def anchor_of(motion, plan, given, item, home)
        carried = home == :origin && ValuePart.carried?(item)
        film = motion.film(plan.every) if home == :origin && !carried
        looked = {}
        left = Keeping::FEW
        anchor = nil
        count = Clock.count_for(plan.every)
        count.times do |i|
          t = plan.every * i / count
          made = film ? film.call(i, count) : answer(motion, plan, given, t)
          left -= Keeping.weight(made)
          anchor ||= ValuePart.anchor_in(made)
          made = ValuePart.instead(made, item, given) if film
          looked[t] = made if left.positive?
          break if anchor && (film.nil? || made.nil?)
        end
        if carried && anchor.nil? # (as frames of what it is on itself, where that can be told)
          back = looked.transform_values { ValuePart.at_home(_1, item, same: true) }
          @looked_at[item] = back.each_value.all? ? back : looked
        elsif anchor || film.nil?
          @looked_at[given] = looked
        end
        anchor
      end

      # --- pictures put together, trails, reactions ------------------------------

      # The block run once with each moving part as a Live room: placed by
      # its room, as at(t) places it, with every word on it kept on its
      # clock part (D11).
      def combine(motion, plan)
        answer, baked = Room.watching_bakes do
          lives = plan.parts.map { live(_1) }
          Motion.quietly(motion.seed) { Motion.reach(plan.block.call(lives)) }
        end
        raise Unexpressible if baked

        answer.is_a?(Motion) ? motion(answer) : still(answer)
      end

      # A part as a combine block gets it (see Motion#roomy).
      def live(part)
        return part unless part.is_a?(Motion)
        return Live.new(part:, art: motion(part)) unless part.plan.is_a?(Motion::Plan::Combine)

        answer = Motion.quietly(part.seed) { Motion.reach(part.plan.block.call(part.plan.parts.map { live(_1) })) }
        raise Unexpressible if answer.is_a?(Motion) # at(t) takes its picture of the moment

        answer
      end

      # The copies of a trail: the moving picture written once (shared) and
      # drawn again k gaps earlier on its clocks, fainter (0.3's formula).
      def trail(_motion, plan)
        shared = Traced.new(motion(plan.source))
        layers = plan.count.downto(1).map do |k|
          copy = plan.gap.positive? ? Later.new(seconds: k * plan.gap, child: shared) : shared
          Styled.new(copy, { opacity: Motion.trail_fade(plan.count, k) })
        end
        Many.new(layers + [shared])
      end

      # D1: the reaction moves the parts it meets first; the rest keeps the
      # page clock.
      def react(_motion, plan)
        node = d1(plan, motion(plan.source))
        value = plan.turn == "value"
        driven(node, plan.targets, value) || begin
          by_room(node, plan.targets, plan.source)
          driven(node.with(child: bake(plan.source, each_once(node, plan.targets, plan.source))), [plan.source], value)
        end
      end

      # The same around +child+, the parts of its source made already; nil
      # when it cannot move them.
      def reacting(plan, child) = driven(d1(plan, child), plan.targets, plan.turn == "value")

      def d1(plan, child) = React.new(turn: plan.turn, fields: fields_of(plan), child:).tap { Clock.note(:d1)[_1] = true }

      # 0.3's reacting picture: it moves all of its motion.
      def react_of(reaction)
        node = React.new(turn: reaction.turn, fields: fields_of(reaction), child: motion(reaction.motion))
        value = reaction.turn == "value"
        targets = Motion.targets(reaction.motion)
        made = driven(node, targets, value) and return one_part(node, made)
        by_room(node, targets, reaction.motion)
        driven(node.with(child: bake(reaction.motion, each_once(node, targets, reaction.motion))), [reaction.motion], value)
      end

      # Who turns a React, and what it sends (an Asobi::Sending), if anything.
      def fields_of(reaction) = Drawing.turn(reaction).merge({ sent: reaction.sent }.compact)

      # +react+ when the parts it meets first are exactly +targets+ (moved
      # by a value when +value+), else nil. A word on the page clock right
      # at the top (the words a one_by_one on a moving group went under)
      # goes outside the React, which then meets the targets below it.
      def driven(react, targets, value)
        wanted = targets.to_h { [_1, true] }.compare_by_identity
        owners = Clock.note(:owners)
        if in_value_part?(react.child)
          inside = driven_in_part(react, targets, value)
          return inside if inside
        else
          met = {}.compare_by_identity
          fine = true
          child = Clock.first_met(react.child) do |part|
            owner = owners[part]
            fine &&= !owner.nil? && wanted.key?(owner)
            met[owner] = true unless owner.nil?
            value ? by_value(part) : part
          end
          return react.with(child:) if fine && met.size == wanted.size
        end

        top = react.child
        return nil unless top.is_a?(Word) && !wanted.key?(owners[top])

        inner = driven(react.with(child: top.child), targets, value)
        inner && top.with(child: inner)
      end

      # driven, when what +react+ is to move is in parts that follow a value
      # (star.pulse.move(right: x * 50).when_clicked), moved and looked at or
      # not: the react goes into the part, around what the part's words were
      # given, as one inside the other each has its own clock. A group with
      # such parts (bars that grow with a sound, one by one) has a react for
      # each of its pictures, when nobody can tell (alike?). nil when it
      # can't be, or the words of a part do more than go around it.
      def driven_in_part(react, targets, value)
        top = react.child
        case top
        when ValuePart
          root, steps = top.motion.chain
          return nil unless root && Clock.moving?(root) && held_frames(top, root, steps)

          within = react.with(child: still(root))
          inner = driven(within, targets, value)
          made = inner && steps.reduce(Held.of(one_part(within, inner))) { |base, step| ValuePart.of(top.value, base, step) }
          made && steps.last.is_a?(ValuePart::Follow) ? made.fit(top.motion.room) : made
        when Transformed, Styled
          inner = driven_in_part(react.with(child: top.art), targets, value) unless top.is_a?(Styled) && moving_window?(top.style)
          return nil unless inner

          top.is_a?(Styled) ? Styled.new(inner, top.style) : Transformed.new(inner, top.matrix)
        when Many
          driven_each(react, targets, value) if alike?(react, targets) && !top.deep? && !moving_window?(top.style)
        end
      end

      # A window that moves has parts of its own for the react.
      def moving_window?(style)
        window = style[:effects]&.[](:clip)
        window.is_a?(Node) && Clock.moving?(window)
      end

      # A click on a group whose pictures each grow from a point of their own
      # that follows a value (bars.pulse(height: 2, from: :bottom).one_by_one)
      # is one click, so there the group is frames, with each picture's places
      # of the value again in every one. With many of those a save would take
      # seconds (and more than MOST_VALUE_PARTS are an error): then each
      # picture grows from that point of its room, as up to 0.5.3, and the
      # tree is made again (Unkept).
      def by_room(react, targets, motion)
        grows = targets.reject { @roomed.key?(_1) }.select do |target|
          plan = target.plan
          plan.is_a?(Motion::Plan::Word) && plan.stagger && plan.is == :pulse && Motion.pivot(plan.params) != :center
        end
        return if grows.empty?

        parts = 0
        each_met(react.child) { |_, inside| parts += 1 if inside }
        return if parts * Clock.count_for(motion.every) <= MOST_CLICKED_PARTS

        grows.each { @roomed[_1] = true }
        raise Unkept
      end

      # A react like +react+ for each picture of the group it is around.
      def driven_each(react, targets, value)
        group = react.child
        wanted = targets.to_h { [_1, false] }.compare_by_identity

        items = group.items.map do |item|
          own = {}.compare_by_identity
          each_met(item) { |part, _| own[Clock.note(:owners)[part]] = true }
          next item if own.empty? # stands still

          return nil unless own.each_key.all? { wanted.key?(_1) }

          own.each_key { wanted[_1] = true }
          driven(react.with(child: item), own.keys, value) || (return nil)
        end
        Many.new(items, group.style) if wanted.each_value.all?
      end

      # A reacting picture (0.3's Reaction) is one part for the words around
      # it, also when +made+ has its reacts further in (driven_in_part): they
      # get +react+, and Clock.holes puts +made+ there in the end.
      def one_part(react, made)
        return made if made.is_a?(React) || Clock.d1?(react)

        React.new(**react.to_h).tap { Clock.note(:apart)[_1] = made }
      end

      # Are many reacts like +react+, one for each picture, the same as the
      # one around them all? Not when the pointer has to find them (each is
      # touched by itself then), when each would play a sound or send a
      # message, or when they would not end at the same time. Nor for a value
      # that turns frames one by one: it has no way to wait (by_value).
      def alike?(react, targets)
        return false if %w[click hover].include?(react.turn) || react.fields.keys.intersect?(%i[sound note sent])

        return targets.uniq { [_1.every, Motion.whole_beats(_1)] }.size == 1 unless react.turn == "value"

        each_met(react.child) { |part, _| return false if part.is_a?(Frames) && part.delay.positive? }
        true
      end

      # Is one of the parts a react around +node+ moves inside a part that
      # follows a value?
      def in_value_part?(node)
        each_met(node) { |_, inside| return true if inside }
        false
      end

      # The parts that Clock.first_met meets in +node+, and those in what the
      # words of a part that follows a value were given (+inside+: true).
      def each_met(node, inside = false, &found)
        case node
        when Word, Frames then found.call(node, inside)
        when ValuePart
          root = node.motion.chain.first
          each_met(still(root), true, &found) if root && Clock.moving?(root)
        when Later then each_met(node.child, inside, &found)
        when Many then node.layers.each { each_met(_1, inside, &found) }
        when Transformed, Styled, Shared, Tiling then each_met(node.art, inside, &found)
        end
      end

      # A part a value moves: a word runs to its farthest point (or its
      # whole loop), frames become the 61 frames of the values 0 to 1; the
      # room is that way only (0.3's value reaction).
      def by_value(node)
        peak = Clock.note(:peaks)[node]
        if node.is_a?(Word)
          b = node.child.box(IDENTITY)
          room = b && Motion.word_room(node.is, node.params, b, node.child, peak ? peak / node.every : 1.0)
          return node.with(peak:, room:)
        end

        to = peak || node.every
        key = node.key && Clock.same_key(node.key, [:value, to])
        film = Clock.film_of(key) { Valued.new(node, to) }
        node.with(room: film, count: Reaction::VALUES, frame: film, value: true, key:)
      end

      # 0.3's frames of +motion+ (its whole loop): what cannot be kept as
      # clock parts. A value runs them to the motion's peak, as 0.3 did.
      # (One row of frames has one clock: it is in beats when everything in
      # it is, else in seconds.) +film+: other pictures over that loop.
      # A reaction inside would never play in them: that is said.
      def bake(motion, film = nil)
        lost = Motion.reaction_in(motion) and raise Reactions.lost(lost)

        every = motion.every
        node = part(motion, Settled.new(film || motion.film(every)), every, peak: motion.peak, beats: Motion.whole_beats(motion),
                                                                            room: (film unless Clock.guessing?))
        Clock.note(:looked)[node] = true if may_look?(motion)
        node
      end

      # The pictures of +motion+ for frames that +react+ plays, when the
      # +targets+ it moves in them are not over at the same time: each plays
      # its own loop once, then rests until the last one is over, and goes its
      # own way out with a value (D12), as when it is a clock part. nil: the
      # pictures of the motion do, as all of them end together, or go round
      # and round (a switch, and the pointer over them).
      def each_once(react, targets, motion)
        value = react.turn == "value"
        return if targets.uniq { [_1.every, (_1.peak if value)] }.size < 2 || react.fields[:toggle]
        return if react.turn == "hover" && !react.fields[:once]

        Film.new(motion.every, Clock.count_for(motion.every)) do |t, _at_end|
          own = targets.to_h { |one| [one, value ? t / motion.every * (one.peak || one.every) : (t < one.every - 1e-9 ? t : 0.0)] }
          Room.resolve(Motion.node_at(motion.moment(t, own.compare_by_identity), t))
        end
      end

      # May a picture of +motion+ at some moment look inside a moving part?
      # (Any with a block that is given one: who made none cannot say.)
      def may_look?(motion)
        plan = motion.plan
        return plan.parts.any?(Motion) if plan.is_a?(Motion::Plan::Combine)

        plan.source.is_a?(Motion) && (plan.is_a?(Motion::Plan::Frames) || may_look?(plan.source))
      end
    end

    # Clock.at: the reel's clocks read in Ruby, with 0.3's formulas.
    class Reading
      def initialize(drives) = @drives = drives

      # +react+: nil on the page clock, else { drive:, turn:, loops:, later: }
      # for the parts a React moves (+loops+: it goes round and round).
      def at(node, t, react)
        case node
        when Word then word(node, t, react)
        when Frames then frames(node, t, react)
        when React
          drive = @drives.is_a?(Hash) ? @drives.fetch(node, 0.0) : @drives
          drive = Value.along(node.fields[:curve], drive)
          loops = node.turn == "hover" && !node.fields[:once]
          at(node.child, t, { drive: drive.to_f, turn: node.turn, loops:, later: 0.0 })
        when Later then at(node.child, t - node.seconds, react && react.merge(later: react[:later] + node.seconds))
        when Hole, HoleArt then raise ArgumentError, "a hole outside frames"
        when Transformed
          inner = at(node.art, t, react)
          inner.equal?(node.art) ? node : Asobi.transform(inner, node.matrix)
        when Styled
          return copy(node, t, react) if Traced.copy?(node)

          Clock.map(node) { at(_1, t, react) }
        else Clock.map(node) { at(_1, t, react) }
        end
      end

      private

      # A copy of a trail: its opacity times the picture's own, as 0.3 did.
      def copy(node, t, react)
        fade = node.style[:opacity]
        Asobi.restyle(at(node.art, t, react)) { |s| s.merge(opacity: ((s[:opacity] || 1.0) * fade).round(6)) }
      end

      def phase(node, t, react)
        return Motion.phase(t - node.delay, node.every) unless react

        later = react[:later]
        if react[:turn] == "value"
          tau = react[:drive] * (node.is_a?(Word) && node.peak ? node.peak : node.every) - later
          return tau / node.every if node.delay.zero? && later.zero?

          return Motion.phase(tau - node.delay, node.every)
        end
        drive = react[:drive]
        drive = 0.0 if !react[:loops] && drive >= node.every # one loop, then rest
        Motion.phase(drive - later - node.delay, node.every)
      end

      # The word's formula at its phase, as the browser's painter works it
      # out from the reel: with an ease, its way (Asobi::Ease) where 0.3
      # went evenly (spin, orbit), by swell, by 4p(1 - p) (bounce) or by
      # (1 - p)² (flash); a pulse +height+ times as high; a shift_color of
      # three colours or more round them all; a sway with an ease swings
      # by its trip, its x*/2 already in its delay (Builder#word_on).
      def word(node, t, react)
        p = phase(node, t, react)
        inner = at(node.child, t, nil)
        q = node.params
        e = q[:ease]
        case node.is
        when "spin" then Asobi.transform(inner, Affine.rotate((q[:clockwise] == false ? -1 : 1) * 360.0 * (e ? Ease.at(e, p) : p)))
        when "pulse"
          Asobi.transform(inner, Motion.pulse_matrix(q[:to], q[:height] || q[:to], Ease.there_and_back(e, p), nil))
        when "sway"
          Asobi.transform(inner, Affine.rotate(e ? q[:by] * (2 * Ease.trip(e, p) - 1) : q[:by] * Math.sin(2 * Math::PI * p)))
        when "orbit" then Asobi.transform(inner, Affine.translate(*Geometry.polar(q[:radius], 360.0 * (e ? Ease.at(e, p) : p))))
        when "bounce"
          Asobi.transform(inner, Affine.translate(0, e ? -q[:height] * Ease.trip(e, p) : -q[:height] * 4 * p * (1 - p)))
        when "drift"
          s = Ease.there_and_back(e, p)
          Asobi.transform(inner, Affine.translate(q[:dx] * s, q[:dy] * s))
        when "fade" then fade(inner, q, Ease.there_and_back(e, p))
        when "flash"
          fall = e ? 1 - Ease.at(e, p) : (1 - p)**2
          amount = (p.zero? ? q[:from] : q[:from] + (q[:to] - q[:from]) * fall).round(9)
          Asobi.restyle(inner) { |s| s.merge(opacity: amount) }
        when "shift_color" then unshift(inner, Motion.shift_mix([q[:from], q[:to], *q[:more]], p, e))
        end
      end

      # +s+: how far out (0 to 1).
      def fade(inner, q, s)
        if q.key?(:from)
          amount = (q[:from] + (q[:to] - q[:from]) * s).round(9)
          return Asobi.restyle(inner) { |style| style.merge(opacity: amount) }
        end
        amount = (1 - (1 - q[:to]) * s).round(9)
        amount == 1 ? inner : Asobi.restyle(inner) { |style| style.merge(opacity: (style[:opacity] || 1.0) * amount) }
      end

      def frames(node, t, react)
        i =
          if node.value then react ? (phase(node, t, react) * (node.count - 1)).round : 0
          else (phase(node, t, react) * node.count + 1e-9).floor
          end
        picture = node.frame.call(i.clamp(0, node.count - 1), node.count)
        inside = node.child && at(node.child, t, nil)
        at(fill(picture, inside), t, nil)
      end

      def fill(node, inside)
        case node
        when Hole then inside
        when Word, Later, React then node.with(child: fill(node.child, inside))
        when Frames then node
        else Clock.map(node) { fill(_1, inside) }
        end
      end

      # Every SHIFT colour of +node+ (its nearest shift_color's) as +color+.
      def unshift(node, color)
        changed = Clock.map(node) { unshift(_1, color) }
        return changed unless changed.is_a?(Styled) || changed.is_a?(Many)

        style = changed.style.to_h { |k, v| [k, v == SHIFT ? color : v] }
        return changed if style == changed.style

        changed.is_a?(Many) ? Many.new(changed.items, style) : Styled.new(changed.art, style)
      end
    end
  end
end
