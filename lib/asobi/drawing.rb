# frozen_string_literal: true

module Asobi
  # The drawing: what a renderer has to do to draw a picture, with nothing
  # left to work out.
  #
  # There are three layers:
  #
  #   the picture   Circle, Many, Styled ... (nodes.rb, many.rb): what it is
  #                 and how big it is. Knows nothing about drawing.
  #   the drawing   this file: the picture as drawing instructions, every
  #                 asobi rule already applied (where a gradient starts and
  #                 ends, which box an effect covers, blend goes outermost).
  #   renderers     SVG (svg.rb) today; a Canvas or WebGL player later. They
  #                 follow the instructions and add their own technique.
  #
  # So two renderers never disagree about a rule: the rule is applied here,
  # once, and they only see its result.
  #
  # == Two forms of the same instructions
  #
  # 1. Step by step (fast, for Ruby renderers). Drawing.draw(picture, painter)
  #    looks at one picture and calls ONE method of +painter+:
  #
  #      painter.circle(r)                    a circle of radius r
  #      painter.ellipse(rx, ry)              an ellipse with radii rx and ry
  #      painter.rect(x, y, width, height)    a rectangle; x, y is its top-left
  #                                           corner (it is centred on the origin)
  #      painter.path(commands, fill_rule)    see Asobi::Path (:nonzero or :evenodd)
  #      painter.text(string, size, font, origin, x, y)
  #                                           words; the point +origin+ of
  #                                           them is at x, y (see "Text")
  #                                           ... with weight: (1 to 1000) and
  #                                           spacing: (between the letters)
  #                                           for words that were given them,
  #                                           and only then
  #      painter.image(file, width, height)   a photo or a logo, an Asobi::ImageFile
  #                                           (see "Photos")
  #      painter.nothing                      draws nothing (Space, or a picture
  #                                           clipped by a window that shows nothing)
  #      painter.transformed(matrix, part)    +part+ under an Affine (six numbers)
  #      painter.styled(style, part)          +part+ in a style (see below)
  #      painter.group(style, parts)          +parts+ in order, the last on top,
  #                                           together in a style
  #      painter.reacting(reaction)           a part whose frames something
  #                                           else turns (see "Reacting parts")
  #      painter.shared(part)                 optional: +part+, which this frame
  #                                           draws several times (the picture
  #                                           in every slice of a kaleidoscope,
  #                                           Asobi::Shared). A painter may draw
  #                                           it once and refer to it for the
  #                                           other copies (SVG: one definition,
  #                                           a <use> per copy). A painter
  #                                           without it simply gets +part+.
  #
  #    A +part+ is a picture again: the painter draws it by handing it back
  #    to Drawing.draw (or to its own memory of parts it already drew, as
  #    SVG does). Whatever the painter's methods answer, Drawing.draw answers.
  #
  # 2. As data (for anything else, e.g. a browser). Drawing.data(picture)
  #    and Drawing.of(picture) answer the same instructions as plain Hashes,
  #    Arrays, Strings, numbers, true/false and nil, ready for JSON.generate.
  #    It is made by one more painter, Recorder, below:
  #
  #      { "shape" => "circle", "r" => 5.0 }
  #      { "shape" => "text", "text" => "ruby", "size" => 16.0, "font" => "sans-serif",
  #        "origin" => "center", "x" => 0.0, "y" => 0.0 }   (and "weight", "spacing", when given)
  #      { "shape" => "image", "id" => "a1b2c3d4e5f6", "kind" => "jpg", "width" => 100.0, "height" => 75.0,
  #        "turn" => 6 }
  #      { "transform" => [a, b, c, d, e, f], "draw" => {...} }
  #      { "style" => {...}, "draw" => {...} }
  #      { "group" => [{...}, ...], "style" => {...} }
  #      { "reacting" => { "turn" => "click", "sound" => "pop" }, "fps" => 30, "frames" => [{...}, ...] }
  #      { "shared" => {...} }       a part drawn several times in this frame
  #
  # == Shapes and transforms
  #
  # Every shape is drawn around the origin, x to the right and y DOWN.
  # Moving it is a transform: x' = a*x + c*y + e, y' = b*x + d*y + f
  # (the order of the six numbers in the data form: a, b, c, d, e, f).
  #
  # == Text
  #
  # Only the renderer knows how wide words really are (asobi's box of a
  # text is an estimate), so the drawing says which point of the words goes
  # where, and the renderer measures from there. +origin+ is :center or a
  # side or corner (:left, :right, :top, :bottom, :top_left ... as in
  # Asobi::Anchor), the point of the words' own box that sits at x, y:
  #
  #   across   :left is where the first letter starts, :right where the
  #            last one ends, otherwise the middle of the words
  #   along    :top is the font's top line (its ascent, above every
  #            letter), :bottom the baseline the letters stand on (tails
  #            such as g and y hang below it), otherwise halfway between
  #            the font's top and bottom lines
  #
  # Centred words are at 0, 0. Words that line up by an edge (in a column
  # flush left, say) have that edge on the side of their box, so the edge
  # is exact in any font and only the far side may differ from the box.
  # Words of any size in a row flush bottom stand on one baseline, as on
  # ruled paper, and those flush top hang from one line.
  #
  # A browser puts the spacing after every letter, the last one too, and
  # takes that for a part of the words. So x is moved on by it: by half for
  # centred words, by all of it for those that end there. The letters are
  # then where this says, and a renderer simply hands the spacing on.
  # (SVG: text-anchor start / middle / end and dominant-baseline
  # text-before-edge / central / alphabetic. A Canvas comes close with
  # textAlign left / center / right and textBaseline top / middle /
  # alphabetic.)
  #
  # == Photos
  #
  # A photo or a logo is drawn +width+ wide and +height+ tall, its middle on
  # the origin, whatever its own shape is. That is its size once it is the
  # right way up: the pixels lie in file.data as the camera wrote them, and
  # file.turn (EXIF's 1..8) says how to turn them.
  #
  # Its colours are its own only when the nearest fill around it is
  # Style::OWN ("own" in the data form; no other shape is ever in that
  # fill). In any other fill it is that colour or gradient, as far as you
  # can see the photo: half see-through stays half see-through, and nothing
  # of its own colours shows. A line goes round its rectangle, whatever the
  # photo shows there.
  #
  # == Style
  #
  # A style is a Hash with any of these (missing means "as around it"):
  #
  #   :fill, :stroke   a CSS colour String ("crimson", "#ff0066", "none"), or
  #                    a gradient Hash (see Drawing.gradient); a :fill may be
  #                    Style::OWN (see "Photos")
  #   :stroke_width    a number, in the picture's own lengths
  #   :opacity         0..1 for the whole group: drawn as one layer, then
  #                    faded (overlapping parts inside do not show through
  #                    each other)
  #   :effects         an Array of effects to apply, first one innermost
  #                    (see Drawing.effect). Present, maybe empty, whenever
  #                    the picture was given effects.
  #   :blend           how the finished group mixes with what is under it
  #                    ("screen", "multiply" ...). Always the outermost step.
  #   :sheet           only on a group with a gradient: { paint:, box: }.
  #                    The gradient (the group's :fill, or else its :stroke,
  #                    as +paint+ says) is drawn ONCE, as one sheet over +box+,
  #                    seen only where the group's shapes are. The shapes
  #                    give only where they are, not their colour: even a
  #                    shape with a colour of its own shows the sheet.
  #   :tiles           only on a group of a kaleidoscope's slices, where the
  #                    kaleidoscope put them (see Drawing.slices?): true. Its
  #                    parts' windows meet edge to edge, so draw the parts
  #                    added up (SVG mix-blend-mode plus-lighter, Canvas
  #                    "lighter"), all in a layer of their own that is then
  #                    laid over what is below as one: where a seam crosses a
  #                    pixel, the two parts of it add up to the whole pixel.
  #
  # A group with a style is drawn in this order, each step around the last:
  #
  #   1. its parts, in its colours (or as the :sheet)
  #   2. :opacity, fading that layer
  #   3. each of :effects, in order (a glow glows around the faded layer)
  #   4. :blend, mixing the result into what is under it
  #
  # Every number in a style (line widths, effect sizes, shadow offsets,
  # boxes, gradient points) is in the picture's own coordinates where the
  # style sits: inside a transform that doubles everything, a blur of 2
  # looks like a blur of 4, and a shadow "2 down" turns when the picture
  # turns. A renderer that works in pixels converts them with the
  # transform it is under at that point.
  #
  # Colours are inherited, as in SVG and in a Canvas save/restore: a shape
  # without a fill of its own uses the nearest fill around it, and the same
  # for stroke and stroke_width. With none at all: DEFAULTS (black fill, no
  # line, line width 1). A colour inside is never overridden by one outside.
  # Opacity is not inherited but multiplies: each group is its own layer.
  #
  # The drawing keeps the style on the group instead of copying the colour
  # down to every shape. That is how the picture is built (DESIGN section
  # 5), it is how SVG and Canvas both work, and it lets a renderer reuse a
  # part it already drew (a trail reuses whole pictures from earlier frames).
  #
  # Lines are always joined and capped round (LINE_JOIN, LINE_CAP).
  #
  # == Reacting parts
  #
  # A reacting part (Asobi::Reaction: flower.pulse.when_clicked) is a short
  # strip of frames drawn ahead of time, and something other than the clock
  # (a click, the pointer, a beat ...) picks which one shows. The painter
  # gets the Reaction itself and asks it:
  #
  #   Drawing.turn(reaction)     who turns the frames: { turn: "click" },
  #                              { turn: "key", key: "a" },
  #                              { turn: "value", from: "mic", what: "low" },
  #                              { turn: "value", slider: "size" },
  #                              { turn: "key", key: "1", toggle: true } ...
  #                              and what it sounds when it starts to play:
  #                              { turn: "click", sound: "pop" },
  #                              { turn: "key", key: "a", note: 60 }
  #                              (the same fields as a part of a reel)
  #   reaction.moments(fps)      [the seconds of each frame, how fast to play
  #                              them (nil for "value")]
  #   reaction.picture_at(s)     the picture of one frame (a part to draw)
  #   reaction.rest              the first frame: the picture at rest
  #
  # A painter that cannot play parts draws reaction.rest in its place, and
  # so does SVG outside a reel (a saved .svg). Inside a reel, SVG writes a
  # marker and the reel carries the part's frames (see Asobi::Reel). In the
  # data form the frames are drawn out in full, at 30 a second.
  module Drawing
    DEFAULTS = { fill: "black", stroke: "none", stroke_width: 1.0, opacity: 1.0 }.freeze
    LINE_JOIN = "round"
    LINE_CAP = "round"
    FONT = "sans-serif" # text without a font of its own
    NO_BOX = Box.new(-1.0, -1.0, 1.0, 1.0) # what a gradient spans on an empty picture

    module_function

    # Hand one picture to +painter+ (see above). The most common kinds come
    # first, because this is asked for every part of every frame.
    def draw(node, painter)
      case node
      when Transformed then painter.transformed(node.matrix, node.art)
      when Styled, Many then dressed(node, painter)
      when Path then painter.path(node.commands, node.fill_rule)
      when Circle then painter.circle(node.r)
      when Ellipse then painter.ellipse(node.rx, node.ry)
      when Rect then painter.rect(-node.w / 2.0, -node.h / 2.0, node.w, node.h)
      when Text then text(node, painter)
      when Image then image(node, painter)
      when Space then painter.nothing
      when Reaction then painter.reacting(node)
      when Tiling then draw(node.art, painter) # only a window says more (see Drawing.effect)
      when Shared then painter.respond_to?(:shared) ? painter.shared(node.art) : draw(node.art, painter)
      when Room then painter.respond_to?(:room) ? painter.room(node) : draw(node.art, painter)
      when Clock::Word then painter.word(node)
      when Clock::Frames then painter.frames(node)
      when Clock::React then painter.react(node)
      when Clock::Later then painter.later(node)
      when Clock::Hole then painter.hole
      else raise ArgumentError, "asobi does not know how to draw #{node.inspect}"
      end
    end

    # A picture with a style, or a group.
    def dressed(node, painter)
      return draw(unstretched(node), painter) if node.style[:effects]&.each_value&.any?(Effects::Stretched)

      if node.is_a?(Styled)
        look = style(node.style) { node.art.box(IDENTITY) }
        return look ? painter.styled(look, node.art) : painter.nothing
      end

      look = style(node.style, group: node.items) { Box.union(node.items.map { _1.box(IDENTITY) }) }
      look = look.merge(tiles: true) if look && slices?(node.items)
      look ? painter.group(look, node.items) : painter.nothing
    end

    # +node+ with each of its effects that is stretched (Effects::Stretched)
    # put around the picture as it was before that, all of it stretched
    # together: a blur then goes as far as the picture is stretched, each
    # way, whatever draws it. The pictures end up where they were.
    def unstretched(node)
      paint = node.style.except(:effects)
      picture = node.is_a?(Many) ? Many.new(node.items, paint) : Styled.new(node.art, paint)
      effects = node.style[:effects]
      effects.except(:blend).chunk_while { |(_, a), (_, b)| stretch_of(a) == stretch_of(b) }.each do |same|
        matrix = stretch_of(same.first.last)
        same = same.to_h.transform_values { _1.is_a?(Effects::Stretched) ? _1.value : _1 }.freeze
        next picture = Styled.new(picture, { effects: same }) unless matrix

        picture = Transformed.new(Styled.new(undone(picture, matrix.inverse_linear), { effects: same }), matrix)
      end
      effects.key?(:blend) ? Styled.new(picture, { effects: effects.slice(:blend).freeze }) : picture
    end

    def stretch_of(effect) = effect.is_a?(Effects::Stretched) ? effect.matrix : nil

    # +picture+ under +matrix+, which undoes what its pictures were moved by:
    # those are then just as they were (to 1e-12), and written without it.
    # Not under a gradient, which is one sheet over where they are now.
    def undone(picture, matrix)
      return Transformed.new(picture, matrix) unless picture.is_a?(Many) && Style.plain?(picture.style)

      items = picture.items.map do |item|
        item = Asobi.transform(item, matrix)
        next item unless item.is_a?(Transformed)

        exact = Affine.new(*item.matrix.deconstruct.map { _1.round(12) })
        exact.identity? ? item.art : Transformed.new(item.art, exact)
      end
      Many.new(items, picture.style)
    end

    # Words where their align says (see Asobi::Text): in the middle of their
    # box, or with one edge exactly on a side of it. +origin+ names the
    # point of the words that goes at x, y (see "Text" above).
    def text(node, painter)
      font = node.font || FONT
      box = node.align == :center ? nil : node.box(IDENTITY)
      set = node.weight || node.spacing
      return painter.text(node.string, node.size, font, :center, 0.0, 0.0) unless box || set

      across = node.across
      x = box ? { left: box.x0, right: box.x1 }.fetch(across, 0.0) : 0.0
      y = box ? { top: box.y0, bottom: box.y1 }.fetch(node.along, 0.0) : 0.0
      origin = box ? node.align : :center
      return painter.text(node.string, node.size, font, origin, x, y) unless set

      x += across == :right ? node.spacing : node.spacing / 2 if node.spacing && across != :left
      painter.text(node.string, node.size, font, origin, x, y, **{ weight: node.weight, spacing: node.spacing }.compact)
    end

    # A photo, unless it is too small to see: a size of 0 draws nothing, like
    # any shape of that size.
    def image(node, painter)
      node.w.positive? && node.h.positive? ? painter.image(node.file, node.w, node.h) : painter.nothing
    end

    # A picture's style as the drawing gives it. A plain style (colours,
    # lines, opacity) is already that, and is handed over as it is. One with
    # gradients or effects is worked out against the box of what is inside
    # (the block answers it; nil when there is nothing to see).
    #
    # Answers nil when the picture is clipped by a window that shows nothing:
    # then nothing at all is drawn, as its box (nil) already says.
    def style(style, group: nil)
      return style if Style.plain?(style)

      box = yield
      spread = style[:spread] || box # a moving picture's gradient spreads over its room
      out = {}
      style.each do |key, value|
        next if key == :effects || key == :spread

        out[key] = value.is_a?(Gradient) ? gradient(value, spread) : value
      end
      if group && spread && (out[:fill].is_a?(Hash) || out[:stroke].is_a?(Hash))
        area = Box.union([Box.new(*spread.deconstruct), box]) # (its words are those of now: what they were in another frame is no part of the picture)
        area = Box.union([area.grow(Style.stroke_width(style) / 2.0), Style.around(group, style, IDENTITY)]) if Style.stroked?(style)
        out[:sheet] = { paint: out[:fill].is_a?(Hash) ? :fill : :stroke, box: area.whole }
      end
      return nil if style[:effects] && !effects(out, style, group ? Style.around(group, style, IDENTITY) : box && lined(box, style))

      out
    end

    def lined(box, style) = Style.stroked?(style) ? box.grow(Style.stroke_width(style) / 2.0) : box

    # The effects of +style+, worked out one by one into +out+. Each one
    # covers the box of everything before it (the picture and its line: +box+,
    # and the effects already applied). An effect on a picture with nothing to
    # see is left out. Answers false when a clip's window shows nothing (so
    # nothing at all is drawn), true otherwise.
    def effects(out, style, box)
      current = box
      list = []
      blend = nil
      style[:effects].each do |key, value|
        if key == :blend
          blend = value
          next
        end
        next unless current

        entry, current = effect(key, value, current)
        return false unless entry

        list << entry
      end
      out[:effects] = list
      out[:blend] = blend if blend && blend != "normal"
      true
    end

    # [one effect as the drawing gives it, the box after it] on a picture
    # whose box (with everything applied so far) is +box+. Every effect
    # says its +box+ and the +area+ it may paint (box plus what it spills).
    # The area, like a clip's window_box and the :sheet's box, has room for
    # all that letters may reach outside their box (Box#whole): what is not
    # in it is cut off. Gradients and places go by the box alone.
    #
    #   { effect: "glow", size:, color: }             color nil: the picture's own
    #   { effect: "blur", amount: }
    #   { effect: "shadow", right:, down:, blur:, color:, opacity: }
    #   { effect: "clip", window: picture, window_box: }   only what shows through
    #                                                      the window's shapes
    #   { effect: "clip", window:, window_box:, tile: true }
    #       a window whose edges tile (Asobi::Tiling: the slices of a
    #       kaleidoscope). Windows that meet along an edge leave no pixel
    #       between them and cover none twice: drawn in their group, the
    #       slices are added up (the group's :tiles, see above), so cut
    #       what is inside as one picture, with smooth edges (a pixel the
    #       edge crosses gets just its share of it). A plain clip never has
    #       the tile key.
    #
    # A clip whose window shows nothing (no box) answers no entry: the
    # picture is then drawn as nothing at all (see Drawing.style).
    #
    # Sizes are lengths in the picture (a blur of 2 is a Gaussian with a
    # standard deviation of 2; a glow of size 4 is the picture blurred by
    # 2, twice over it, then the sharp picture on top).
    def effect(key, value, box)
      after = Effects.grow(box, { key => value }, IDENTITY)
      entry =
        case key
        when :glow then { effect: "glow", size: value[:size], color: value[:color] }
        when :blur then { effect: "blur", amount: value }
        when :shadow then { effect: "shadow", **value }
        when :clip
          window_box = value.box(IDENTITY)
          if window_box
            clip = { effect: "clip", window: value, window_box: window_box.whole }
            clip[:tile] = true if tiling?(value)
            clip
          end
        end
      if entry
        entry[:box] = box
        entry[:area] = after&.whole
      end
      [entry, after]
    end

    # Is +window+ one whose edges must tile (Asobi::Tiling), maybe moved as
    # a whole (a group's clip moves along with the group)?
    def tiling?(window)
      window = window.art while window.is_a?(Transformed)
      window.is_a?(Tiling)
    end

    # Are +parts+ the slices of one kaleidoscope where it put them: two or
    # more pictures, each one shared picture (the same object) seen through
    # a window that tiles, all moved alike? Their windows then meet edge to
    # edge without overlapping, and the group is drawn added up (:tiles).
    # Slices moved apart (dots.in_row) or mixed with other pictures are
    # drawn like any group.
    def slices?(parts)
      return false if parts.size < 2

      shared = matrix = nil
      parts.all? do |part|
        moved = IDENTITY
        while part.is_a?(Transformed)
          moved *= part.matrix
          part = part.art
        end
        window = part.is_a?(Styled) && part.style[:effects]&.[](:clip)
        next false unless window && tiling?(window)

        inside = part.art
        inside = inside.art while inside.is_a?(Transformed)
        inside.is_a?(Shared) && (shared ||= inside).equal?(inside) && (matrix ||= moved) == moved
      end
    end

    # Who turns the frames of a reacting part, and what it sounds: a named
    # sound (sound:) or a MIDI note number (note:), never both, nothing
    # when it is silent (see "Reacting parts" above). A value has one source:
    # from: (with what:), slider: (a slider's name), key:, beat: ("mic" or
    # "music"), osc: (an OSC address, with lo: and hi:, the ends of its
    # in:, or with hit: true for on_osc) or midi: (a knob or a pad, "cc:21",
    # with hit: true for on_midi); toggle: true is a switch (a click's, a
    # key's, a pad's, or a value of a key's or a pad's). turn "osc" has its
    # osc:, turn "midi" its midi:.
    # once: true is a hover that plays once (when_hovered). curve: is what a
    # sum makes of a value, by(low * 0.5) (Value#curve).
    # Only the fields it has, in this order (the order the browser's check
    # copies a react in: DESIGN.md section 16, "Canvas リール v1", and
    # section 17); none of once:, slider:, beat:, osc:, midi:, curve: and toggle: is
    # in a reel of SVG frames (it cannot play them: Reel.svg_values!).
    def turn(reaction)
      out = { turn: reaction.turn }
      out[:once] = true if reaction.once
      out[:key] = reaction.key if reaction.key
      out[:from] = reaction.from if reaction.from
      out[:slider] = reaction.slider if reaction.slider
      out[:beat] = reaction.beat if reaction.beat
      out[:what] = reaction.what if reaction.what
      out[:band] = reaction.band if reaction.band
      out[:bands] = reaction.bands if reaction.band && reaction.bands
      if reaction.osc
        out[:osc] = reaction.osc
        out[:lo] = reaction.lo unless reaction.lo.nil?
        out[:hi] = reaction.hi unless reaction.hi.nil?
      end
      out[:midi] = reaction.midi if reaction.midi
      out[:hit] = true if reaction.hit
      out[:curve] = reaction.curve if reaction.curve
      out[:toggle] = true if reaction.toggle
      case reaction.sound
      when String then out[:sound] = reaction.sound
      when Integer then out[:note] = reaction.sound
      end
      out
    end

    # A gradient laid over +box+ (in the coordinates of the picture it
    # paints): from one colour to the other.
    #
    #   { gradient: "linear", x1:, y1:, x2:, y2:, colors: [from, ..., to] }
    #       from the first colour at (x1, y1) to the last at (x2, y2),
    #       unchanging across the flow
    #   { gradient: "radial", cx:, cy:, r:, colors: [from, ..., to] }
    #       from the first colour at the centre to the last at radius r
    #
    # +colors+ are evenly spaced along the flow (2, 3 or 5 of them: see
    # Drawing.colors); between two neighbours a renderer blends plainly.
    # Past either end, the end colour carries on.
    def gradient(g, box)
      box ||= NO_BOX
      colors = colors(g.from, g.to)
      if g.around
        r = [[box.width, box.height].max / 2.0, 1e-3].max
        return { gradient: "radial", cx: box.cx, cy: box.cy, r:, colors: }
      end

      radians = g.angle * Math::PI / 180
      dx = Affine.tidy(-Math.sin(radians))
      dy = Affine.tidy(Math.cos(radians))
      half = (dx.abs * box.width + dy.abs * box.height) / 2.0
      if half < 1e-6 # a flat line across the flow: let it flow along the line
        dx, dy = box.width >= box.height ? [1.0, 0.0] : [0.0, 1.0]
        half = [box.width, box.height].max / 2.0
        half = 1.0 if half < 1e-6
      end
      { gradient: "linear", x1: box.cx - dx * half, y1: box.cy - dy * half,
        x2: box.cx + dx * half, y2: box.cy + dy * half, colors: }
    end

    # The colours of a gradient from +from+ to +to+, evenly spaced from the
    # first to the last: what asobi's mix (Color.mix, in Oklab) gives there.
    #
    # A renderer blends two neighbours plainly (in sRGB, as SVG and Canvas
    # do), which dulls the middle (blue to yellow through gray). So the
    # gradient carries as many colours as that needs: just the two ends when
    # the plain blend is already within CLOSE of the mix all the way
    # (deeppink to crimson), else 3, else 5 (blue to yellow), the most it
    # ever writes: each colour is written into every frame of a motion.
    # Colours that do not mix (none, currentcolor) stay as the two ends; a
    # see-through end always gets 5 (renderers blend see-through colours in
    # different ways).
    #
    # Worked out once per pair and remembered, up to PAIRS pairs in all
    # (a motion can shade from one colour to a new one every frame).
    def colors(from, to)
      found = @colors[from]&.[](to)
      return found if found

      if @pairs >= PAIRS
        @colors = {}
        @pairs = 0
      end
      @pairs += 1
      (@colors[from] ||= {})[to] = colors_now(from, to).freeze
    end

    # How close a plain blend must stay to the mix: 0.02 in Oklab, about
    # the smallest difference an eye can see (CSS uses the same number).
    CLOSE = 0.02
    SAMPLES = 16 # points along the gradient where that is checked
    PAIRS = 4096 # pairs of colours remembered by colors
    @colors = {}
    @pairs = 0

    def colors_now(from, to)
      a = Color.rgba(from)
      b = Color.rgba(to)
      return [from, to] unless a && b

      mix = ->(t) { t.zero? ? from : (t == 1 ? to : Color.mix(from, to, t)) }
      tried = a[3] < 1 || b[3] < 1 ? [5] : [2, 3, 5]
      tried.each do |count|
        list = Array.new(count) { |i| mix.call(i.fdiv(count - 1)) }
        return list if count == tried.last || plain_close?(list, mix)
      end
    end

    # Does blending neighbours of +list+ plainly stay within CLOSE of +mix+?
    def plain_close?(list, mix)
      rgbs = list.map { Color.rgba(_1) }
      (1...SAMPLES).all? do |k|
        t = k.fdiv(SAMPLES)
        place = t * (list.size - 1)
        i = [place.floor, list.size - 2].min
        u = place - i
        blend = rgbs[i].first(3).zip(rgbs[i + 1]).map { |p, q| p + (q - p) * u }
        Math.sqrt(Color.oklab(mix.call(t)).zip(Color.oklab_of(*blend)).sum { |p, q| (p - q)**2 }) <= CLOSE
      end
    end

    # --- the page ------------------------------------------------------------

    # Everything about drawing +art+ as a whole page:
    #
    #   view        [x, y, width, height] of the picture to show
    #   paper       [width, height] in pixels, or nil (the renderer chooses)
    #   background  a CSS colour, or nil for see-through
    #   grain       fine grain over the page, its strength 0..1, or nil
    #   picture     the picture (its drawing, in the data form)
    #
    # and the rules that hold everywhere: line_join, line_cap, defaults.
    # Options as for to_svg: margin:, on:, paper:, grain:.
    def page(art, margin: nil, on: :white, paper: nil, grain: nil)
      strength = grain_strength(grain)
      view = view(art.box(IDENTITY), margin:, paper:)
      size = paper && paper_size(paper)
      background = Color.background(on)
      background = nil if %w[none transparent].include?(background)
      { view:, paper: size, background:, grain: strength,
        line_join: LINE_JOIN, line_cap: LINE_CAP, defaults: DEFAULTS, picture: art }
    end

    # The view [x, y, width, height] for a box (or a picture): the box plus
    # a margin, or the paper centred on the origin. An empty picture gets a
    # small square so the page is never zero-sized.
    def view(box_or_art = nil, margin: nil, paper: nil)
      if paper
        w, h = paper_size(paper)
        return [-w / 2.0, -h / 2.0, w, h]
      end

      box = box_or_art.is_a?(Box) || box_or_art.nil? ? box_or_art : Asobi.art(box_or_art).box(IDENTITY)
      box ||= Box.new(-10.0, -10.0, 10.0, 10.0)
      margin ||= [[box.width, box.height].max * 0.08, 2.0].max
      Check.number(margin, word: :to_svg, name: :margin, example: "to_svg(margin: 10)", min: 0)
      box.grow(margin).to_a
    end

    def paper_size(paper)
      sides = paper.is_a?(Array) && paper.size == 2
      return paper.map(&:to_f) if sides && paper.all? { Check.number?(_1) && _1.positive? }

      follows = sides && paper.index { Value.number?(_1) }
      raise Check.not_a_number(paper[follows], :paper, %i[width height][follows], nil) if follows

      raise Messages.error(ArgumentError, :bad_paper, got: Check.shown(paper))
    end

    # true is 0.12; false or nil is none; a number from 0 to 1.
    def grain_strength(grain)
      return nil if grain.nil? || grain == false
      return 0.12 if grain == true

      Check.number(grain, word: :grain, name: :grain, example: "show flower, grain: 0.3", min: 0, max: 1)
      grain.zero? ? nil : grain.to_f
    end

    # --- the data form -------------------------------------------------------

    # The whole page as plain data, for JSON.generate (options as for page).
    #
    #   JSON.generate(Asobi::Drawing.of(flower, on: :black))
    # (In one Memo.during, so a part met many times is measured and
    # recorded once.)
    def of(art, **options) = Memo.during { plain(page(Asobi.art(art), **options)) }

    # One picture's drawing as plain data. While a reel or document is being
    # built (Memo.during), a picture object already recorded is answered
    # from the notes, so a part shared by many frames is recorded once.
    def data(node) = Memo.recall(:drawing, node) { draw(node, Recorder) }

    # Any value of the step-by-step form as plain data: Symbol keys and
    # names become Strings, a Box becomes [x, y, width, height], an Affine
    # its six numbers, and a picture its drawing.
    def plain(value)
      case value
      when Hash then value.to_h { |k, v| [k.to_s, plain(v)] }
      when Array then value.map { plain(_1) }
      when Symbol then value.to_s
      when Box then value.to_a
      when Affine then [value.a, value.b, value.c, value.d, value.e, value.f]
      when Node then data(value)
      else value
      end
    end

    # The painter that writes the data form down.
    module Recorder
      module_function

      def circle(r) = { "shape" => "circle", "r" => r }
      def ellipse(rx, ry) = { "shape" => "ellipse", "rx" => rx, "ry" => ry }
      def rect(x, y, width, height) = { "shape" => "rect", "x" => x, "y" => y, "width" => width, "height" => height }

      def path(commands, fill_rule)
        { "shape" => "path", "commands" => Drawing.plain(commands), "fill_rule" => fill_rule.to_s }
      end

      def text(string, size, font, origin, x, y, **more)
        { "shape" => "text", "text" => string, "size" => size, "font" => font, "origin" => origin.to_s, "x" => x, "y" => y,
          **more.transform_keys(&:to_s) }
      end

      # What the file is, not where it is nor what is in it.
      def image(file, width, height)
        { "shape" => "image", "id" => file.id, "kind" => file.kind.to_s, "width" => width, "height" => height, "turn" => file.turn }
      end

      def nothing = { "shape" => "nothing" }
      def transformed(matrix, part) = { "transform" => Drawing.plain(matrix), "draw" => Drawing.data(part) }
      def styled(style, part) = { "style" => Drawing.plain(style), "draw" => Drawing.data(part) }
      def group(style, parts) = { "group" => parts.map { Drawing.data(_1) }, "style" => Drawing.plain(style) }

      def shared(part) = { "shared" => Drawing.data(part) }

      # Every frame drawn out, at 30 a second (the first is the rest picture).
      def reacting(reaction)
        seconds, fps = reaction.moments
        out = { "reacting" => Drawing.plain(Drawing.turn(reaction)) }
        out["fps"] = fps if fps
        out["frames"] = seconds.map { Drawing.data(reaction.picture_at(_1)) }
        out
      end
    end
  end
end
