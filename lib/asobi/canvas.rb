# frozen_string_literal: true

require "json"

module Asobi
  # The Canvas renderer, Ruby side: it follows a drawing (drawing.rb) and
  # writes a Canvas reel (DESIGN.md section 16, "Canvas リール v1"), which a
  # browser draws on a Canvas 2D (lib/asobi/web/paint.js). For now only a
  # still picture with no reacting part becomes a Canvas reel; everything
  # else stays an SVG reel (Asobi::Reel).
  #
  # The reel is plain data, ready for JSON.generate: tables of colours,
  # gradients, looks, shapes, fonts and shared parts, each written once and
  # referred to by its number, and the scene, a tree of nodes:
  #
  #   ["draw", shape, look]          one shape (numbers in shapes and looks)
  #   ["group", [node, ...]]         in order, the last on top
  #   ["move", x, y, node]           moved
  #   ["place", [a, b, c, d, e, f], node]   under any transform (Affine)
  #   ["look", {...}, node]          see-through, effects, blend (one layer)
  #   ["tiles", [node, ...]]         a kaleidoscope's slices, added up
  #   ["use", shared]                a part written once in "shared"
  #
  # Every rule of asobi is already applied by the drawing; colours are
  # numbers ([r, g, b, alpha]), and every shape names its own look, so the
  # browser never inherits colours nor reads a colour name.
  module Canvas
    VERSION = 1
    FPS = 60 # what a reel's parts will be made at (stage 2); a still has none
    MAX_NODES = 200_000 # nodes drawn in one frame, every copy of a shared part counted
    MAX_CHARS = 20_000_000 # the reel as JSON, in the characters a browser counts
    MAX_DEPTH = 1_000 # nodes inside nodes, from the scene down
    # What one frame draws: the numbers of its paths and the characters of
    # its words, every shape as often as it is drawn (each copy counted).
    MAX_WORK = 20_000_000
    MAX_TEXT = 10_000 # characters in one text (as a browser counts them, see length)
    MAX_FONT = 100 # characters in one font name
    MAX_NAMES = 32 # names in one font
    PATH = { move: 0, line: 1, cubic: 2, quad: 3, close: 4 }.freeze # Q (3) is never written yet
    # Font names a browser knows as kinds of font, written without quotes.
    GENERIC_FONTS = %w[serif sans-serif monospace cursive fantasy system-ui].freeze
    # What a font name may hold: letters and marks of any script, digits,
    # spaces, hyphens, underscores and dots.
    FONT_NAME = /\A[\p{L}\p{M}\p{Nd} _.\-]+\z/
    BLACK = [0, 0, 0, 1].freeze
    NOWHERE = [0, 0, 0, 0].freeze # see-through
    REACTS = :asobi_canvas_reacts # thrown when a part reacts
    FOUR_BYTES = "\xF0-\xF4".b.freeze # the first bytes of UTF-8's four-byte characters

    module_function

    # The Canvas reel of +art+, a still picture, or nil when a part of it
    # reacts (a reacting part needs the SVG reel for now). +view+ is the
    # view as Reel works it out, +background+ a CSS colour and +grain+ a
    # strength (or nil); code, controls and song as in an SVG reel.
    #
    # Raises a teaching error when a font or a text cannot go into the reel
    # (FONT_NAME, MAX_FONT, MAX_NAMES, MAX_TEXT), or when the reel would be
    # too big for a browser (MAX_NODES, MAX_DEPTH, MAX_WORK, MAX_CHARS):
    # those pictures can be drawn with renderer: :svg.
    def reel(art, view:, background: "white", grain: nil, code: nil, controls: true, song: nil)
      builder = Builder.new
      scene = catch(REACTS) { [Memo.during { builder.scene(Asobi.art(art)) }] }
      return nil unless scene

      reel = { "asobi" => "canvas", "v" => VERSION, "view" => view.map { num(_1) },
               "background" => rgba(background) || NOWHERE, "fps" => FPS }
      reel.merge!(builder.tables)
      reel["scene"] = scene.first
      reel["grain"] = num(grain) if grain
      reel["code"] = code
      reel["error"] = nil
      reel["controls"] = false unless controls
      reel["song"] = song if song
      length = length(Reel.json(reel))
      raise Messages.error(ArgumentError, :canvas_too_long, length: length) if length > MAX_CHARS

      reel
    end

    # How long a browser finds +text+ (UTF-8): JavaScript counts a character
    # outside the Basic Multilingual Plane (most emoji) as two, and those
    # are the characters of four bytes, whose first byte is F0 to F4.
    def length(text)
      return text.length if text.ascii_only?

      text.length + text.b.count(FOUR_BYTES)
    end

    # A number as the reel writes it: rounded like SVG (Asobi.fmt), and an
    # Integer when it is whole, so JSON has no ".0" (and never "-0").
    def num(number)
      rounded = number.to_f.round(3)
      return 0 if rounded.zero?

      whole = rounded.to_i
      whole == rounded ? whole : rounded
    end

    # A CSS colour (Color.css) as [r, g, b, alpha]: r, g, b whole numbers
    # from 0 to 255, alpha from 0 to 1. nil for "none". currentcolor is
    # black, as in a page with no colour of its own.
    def rgba(css)
      key = css.to_s.strip.downcase
      return nil if key == "none"
      return BLACK if key == "currentcolor"

      r, g, b, a = Color.rgba(css)
      r ? [r.round, g.round, b.round, num(a)].freeze : BLACK
    end

    # The font names of a text's font, as the reel lists them:
    # "Menlo, monospace" is ["Menlo", "monospace"]. Spaces inside a name
    # are one space; a kind of font (GENERIC_FONTS, ui-...) is in small
    # letters, as a browser matches it. A name with anything but letters,
    # digits, spaces, hyphens, underscores and dots is a teaching error:
    # it could not be written safely into the browser's font. So are more
    # than MAX_NAMES names, and a name longer than MAX_FONT. A name is
    # checked as it is written (a kind of font in small letters can be
    # longer: "İ" is an "i" and a dot).
    def font(text)
      names = text.to_s.split(",").map { _1.strip.gsub(/\s+/, " ") }.reject(&:empty?)
      names = [Drawing::FONT] if names.empty?
      raise Messages.error(ArgumentError, :canvas_font_names, count: names.size) if names.size > MAX_NAMES

      names.map do |name|
        small = name.downcase
        name = small if GENERIC_FONTS.include?(small) || small.start_with?("ui-")
        raise Messages.error(ArgumentError, :canvas_font, got: text.inspect) unless name.match?(FONT_NAME)

        long = length(name)
        raise Messages.error(ArgumentError, :canvas_font_long, length: long) if long > MAX_FONT

        name
      end.freeze
    end

    # The painter that builds one Canvas reel (see Asobi::Drawing for what
    # each method is asked to draw). Each method answers a node, or nil
    # when nothing shows, and leaves in @nodes, @depth and @work how many
    # nodes that node is, how deep, and how many path numbers and
    # characters it draws (0 for nil), counted as the limits count them:
    # every node under it once, a use as its shared part.
    #
    # Colours are inherited here, not in the browser: the look around a
    # part (its fill, line and line width, as Drawing::DEFAULTS start them)
    # is the context, and every shape is drawn in the look its context
    # gives. A part met again in the same context is built once (a trail,
    # a firework's one spark): the same node is used again.
    class Builder
      DEFAULT = ["black", "none", 1.0].freeze # Drawing::DEFAULTS: fill, stroke, stroke_width

      def initialize
        @colors = []
        @color_index = {}
        @css_index = {}
        @gradients = []
        @gradient_index = {}
        @looks = []
        @look_index = {}
        @shapes = []
        @shape_index = {}
        @shape_work = [] # shape number => path numbers or characters
        @fonts = []
        @font_index = {}
        @font_of = {}
        @shared = []
        @contexts = { DEFAULT => DEFAULT }
        @look_of = {}.compare_by_identity # context => look number, or false when it draws nothing
        @memo = {}.compare_by_identity # context => { part => [node, nodes, depth, work] }
        @shared_of = {}.compare_by_identity # context => { part => [number, nodes, depth, work] }
        @context = DEFAULT
        @nodes = 0
        @depth = 0
        @work = 0
      end

      # How many nodes the node just built is, how deep, and how much it
      # draws (after scene: the whole scene's, as the limits count them).
      attr_reader :nodes, :depth, :work

      def tables
        { "colors" => @colors, "gradients" => @gradients, "looks" => @looks, "shapes" => @shapes,
          "fonts" => @fonts, "shared" => @shared }
      end

      # The scene of a whole picture: its root node (an empty group when
      # nothing shows).
      def scene(art) = build(art) || grown(["group", []], 0, 0, 0)

      # --- shapes --------------------------------------------------------------

      def circle(r)
        r = num(r)
        r.positive? ? draw(["circle", r]) : nothing
      end

      def ellipse(rx, ry)
        rx = num(rx)
        ry = num(ry)
        rx.positive? && ry.positive? ? draw(["ellipse", rx, ry]) : nothing
      end

      def rect(x, y, width, height)
        width = num(width)
        height = num(height)
        width.positive? && height.positive? ? draw(["rect", num(x), num(y), width, height]) : nothing
      end

      def path(commands, fill_rule)
        return nothing if commands.empty?

        numbers = []
        commands.each do |name, *n|
          numbers << PATH.fetch(name)
          n.each { numbers << num(_1) }
        end
        draw(["path", numbers, fill_rule.to_s])
      end

      def text(string, size, font, origin, x, y)
        size = num(size)
        return nothing if string.empty? || !size.positive?

        length = Canvas.length(string)
        raise Messages.error(ArgumentError, :canvas_text_long, length:) if length > MAX_TEXT

        draw(["text", string, size, font_number(font), origin.to_s, num(x), num(y)])
      end

      def nothing
        @nodes = 0
        @depth = 0
        @work = 0
        nil
      end

      # --- putting together ------------------------------------------------------

      # Transforms directly inside each other become one.
      def transformed(matrix, part)
        while part.is_a?(Transformed)
          matrix *= part.matrix
          part = part.art
        end
        inside = build(part)
        return inside unless inside

        e = num(matrix.e)
        f = num(matrix.f)
        if matrix.translation?
          return inside if e.zero? && f.zero?

          grown(["move", e, f, inside], @nodes, @depth, @work)
        else
          numbers = [num(matrix.a), num(matrix.b), num(matrix.c), num(matrix.d), e, f]
          grown(["place", numbers, inside], @nodes, @depth, @work)
        end
      end

      def styled(style, part) = painted(style, [part])
      def group(style, parts) = painted(style, parts)

      # A part this frame draws several times (the picture in every slice of
      # a kaleidoscope): written once in "shared" for each look around it,
      # and a use of it for each copy. A shared part refers only to shared
      # parts written before it.
      def shared(part)
        table = (@shared_of[@context] ||= {}.compare_by_identity)
        found = table[part]
        unless found
          inside = build(part)
          return inside unless inside

          @shared << inside
          found = table[part] = [@shared.size - 1, @nodes, @depth, @work].freeze
        end
        grown(["use", found[0]], found[1], found[2], found[3])
      end

      # A reacting part needs the player's SVG reel for now.
      def reacting(_reaction) = throw(REACTS)

      private

      # Canvas.num, here again: it is asked for every number of every node.
      def num(number)
        rounded = number.to_f.round(3)
        return 0 if rounded.zero?

        whole = rounded.to_i
        whole == rounded ? whole : rounded
      end

      # The node of +part+ in the current context: built once, then the
      # same node again (with its counts).
      def build(part)
        memo = (@memo[@context] ||= {}.compare_by_identity)
        found = memo[part]
        if found
          @nodes = found[1]
          @depth = found[2]
          @work = found[3]
          return found[0]
        end
        node = Drawing.draw(part, self)
        memo[part] = [node, @nodes, @depth, @work].freeze
        node
      end

      # +node+, one node over what is under it (+nodes+ of them, +depth+
      # deep, drawing +work+), within the limits.
      def grown(node, nodes, depth, work)
        @nodes = nodes + 1
        @depth = depth + 1
        @work = work
        raise Messages.error(ArgumentError, :canvas_too_many) if @nodes > MAX_NODES
        raise Messages.error(ArgumentError, :canvas_too_deep) if @depth > MAX_DEPTH
        raise Messages.error(ArgumentError, :canvas_too_much) if @work > MAX_WORK

        node
      end

      def draw(shape)
        look = look_number(@context)
        return nothing unless look

        number = @shape_index[shape] ||= begin
          @shape_work << work_of(shape)
          (@shapes << shape.freeze).size - 1
        end
        @nodes = 1
        @depth = 1
        @work = @shape_work[number]
        raise Messages.error(ArgumentError, :canvas_too_much) if @work > MAX_WORK

        ["draw", number, look]
      end

      # What drawing +shape+ takes, every time it is drawn: the numbers of
      # its path, or the characters of its words (as a browser counts them).
      def work_of(shape)
        case shape[0]
        when "path" then shape[1].size
        when "text" then Canvas.length(shape[1])
        else 0
        end
      end

      # Parts drawn in a style (Drawing.style): in its colours, then as one
      # layer for see-through, effects and blend (a "look" node), in the
      # order of Asobi::Drawing: the parts (or the sheet), opacity, each
      # effect, blend. Parts no one can see are not built at all.
      def painted(style, parts)
        alpha = style[:opacity] && num(style[:opacity])
        return nothing if alpha && !alpha.positive?

        outer = @context
        sheet = style[:sheet]
        @context = sheet ? solid_context(style) : context_with(outer, style)
        inside =
          begin
            if style[:tiles] then many(parts, tiles: true)
            elsif parts.size == 1 then build(parts[0])
            else many(parts)
            end
          ensure
            @context = outer
          end
        return nothing unless inside

        nodes = @nodes
        depth = @depth
        work = @work
        look = {}
        look["alpha"] = alpha if alpha && alpha < 1
        regions = []
        if sheet
          box = sheet[:box]
          box = box.grow([box.width, box.height].max * 0.01 + 0.5)
          look["sheet"] = [gradient_number(style[sheet[:paint]]), *area(box)]
          regions << box
        end
        if (list = style[:effects]) && !list.empty?
          effects = []
          list.each do |effect|
            entry = effect_entry(effect)
            return nothing unless entry

            if effect[:effect] == "clip"
              nodes += @nodes
              depth = @depth if @depth > depth
              work += @work
            end
            effects << entry
            regions << region(effect)
          end
          look["effects"] = effects
        end
        look["blend"] = style[:blend] if style[:blend]
        @nodes = nodes
        @depth = depth
        @work = work
        return inside if look.empty?

        if look.size == 1 && look.key?("alpha") && (faded = fade(inside, look["alpha"]))
          return faded
        end

        look["region"] = area(Box.union(regions)) unless regions.empty?
        grown(["look", look, inside], nodes, depth, work)
      end

      # The nodes of several parts: a group (a plain group inside is laid
      # into it, and one part is itself), or with +tiles+ the slices of a
      # kaleidoscope, added up.
      def many(parts, tiles: false)
        list = []
        nodes = 0
        depth = 0
        work = 0
        parts.each do |part|
          node = build(part)
          next unless node

          if !tiles && node[0] == "group"
            list.concat(node[1])
            nodes += @nodes - 1
            depth = @depth - 1 if @depth - 1 > depth
          else
            list << node
            nodes += @nodes
            depth = @depth if @depth > depth
          end
          work += @work
          raise Messages.error(ArgumentError, :canvas_too_many) if nodes > MAX_NODES
          raise Messages.error(ArgumentError, :canvas_too_much) if work > MAX_WORK
        end
        return nothing if list.empty?

        if list.size == 1
          @nodes = nodes
          @depth = depth
          @work = work
          return list[0]
        end
        grown([tiles ? "tiles" : "group", list], nodes, depth, work)
      end

      # One effect from the drawing as the reel writes it, or nil when it
      # leaves nothing to see (a clip whose window shows nothing). A clip
      # leaves the counts of its window in @nodes, @depth and @work.
      #
      # Each blur is written as its standard deviation (what CSS blur() and
      # SVG stdDeviation take), worked out as SVG does: a glow of size 4 is
      # the picture blurred by 2, twice over it, then the sharp picture on
      # top; a shadow of blur 3 is the picture's shape blurred by 1.5, moved,
      # in its colour (the shadow's opacity in its alpha), under the picture.
      def effect_entry(effect)
        case effect[:effect]
        when "glow"
          sigma = num(effect[:size] / 2.0)
          effect[:color] ? ["glow", sigma, color_number(rgba(effect[:color]) || BLACK)] : ["glow", sigma]
        when "blur" then ["blur", num(effect[:amount])]
        when "shadow"
          r, g, b, a = rgba(effect[:color]) || BLACK
          ["shadow", num(effect[:right]), num(effect[:down]), num(effect[:blur] / 2.0),
           color_number([r, g, b, num(a * effect[:opacity])].freeze)]
        when "clip"
          window = window_node(effect[:window])
          window && [effect[:tile] ? "tile" : "clip", window]
        end
      end

      # A window is a picture of its own: drawn in the default look, and
      # only where it covers counts.
      def window_node(window)
        outer = @context
        @context = DEFAULT
        build(window)
      ensure
        @context = outer
      end

      # Where an effect may paint, as SVG cuts it (its filter or mask region).
      def region(effect)
        if effect[:effect] == "clip"
          b = effect[:window_box]
          b.grow([b.width, b.height].max * 0.05 + 1)
        else
          b = effect[:area]
          b.grow([b.width, b.height].max * 0.05 + 2)
        end
      end

      def area(box) = [num(box.x0), num(box.y0), num([box.width, 0.001].max), num([box.height, 0.001].max)]

      # A shape seen through a fade, as one shape: a draw in one plain
      # colour, filled or lined (not both, and not words), faded, is that
      # shape in the colour with the fade in its alpha, pixel for pixel.
      # nil when that does not hold.
      def fade(node, alpha)
        case node[0]
        when "draw"
          look = @looks[node[2]]
          key = look.size == 1 ? "fill" : "stroke"
          return nil unless look.key?(key) && (look.size == 1 || look.size == 2 && look.key?("width"))
          return nil if @shapes[node[1]][0] == "text"

          r, g, b, a = @colors[look[key]]
          ["draw", node[1], look_entry(look.merge(key => color_number([r, g, b, num(a * alpha)].freeze)))]
        when "move" then (inside = fade(node[3], alpha)) && ["move", node[1], node[2], inside]
        when "place" then (inside = fade(node[2], alpha)) && ["place", node[1], inside]
        end
      end

      # --- looks and tables --------------------------------------------------------

      def context_with(outer, style)
        fill = style.fetch(:fill, outer[0])
        stroke = style.fetch(:stroke, outer[1])
        width = style.fetch(:stroke_width, outer[2])
        return outer if fill.equal?(outer[0]) && stroke.equal?(outer[1]) && width.equal?(outer[2])

        context([fill, stroke, width])
      end

      # Inside a sheet only where the shapes are counts (Drawing, :sheet):
      # the group's own look, a gradient as black, over the defaults.
      def solid_context(style)
        solid = ->(paint) { paint.is_a?(Hash) ? "black" : paint }
        context([style.key?(:fill) ? solid.call(style[:fill]) : DEFAULT[0],
                 style.key?(:stroke) ? solid.call(style[:stroke]) : DEFAULT[1],
                 style.fetch(:stroke_width, DEFAULT[2])])
      end

      # One object for each different context, so the notes on it are shared.
      def context(key) = @contexts[key] ||= key.freeze

      # The number of the look a context gives a shape, or false when it
      # draws nothing (no fill, no line). A line is drawn only when it is
      # wider than 0.
      def look_number(context)
        found = @look_of[context]
        return found unless found.nil?

        fill, stroke, width = context
        look = {}
        paint(look, "fill", fill)
        width = num(width)
        if width.positive?
          before = look.size
          paint(look, "stroke", stroke)
          look["width"] = width if look.size > before
        end
        @look_of[context] = look.empty? ? false : look_entry(look)
      end

      def look_entry(look) = @look_index[look] ||= (@looks << look.freeze).size - 1

      # A fill or a line: a colour, a gradient, or nothing (none, or a
      # colour that cannot be seen).
      def paint(look, name, value)
        if value.is_a?(Hash)
          look["#{name}_gradient"] = gradient_number(value)
        elsif (number = @css_index.fetch(value) { @css_index[value] = visible_color(value) })
          look[name] = number
        end
      end

      def visible_color(css)
        found = rgba(css)
        found && found[3].positive? ? color_number(found) : nil
      end

      def color_number(rgba) = @color_index[rgba] ||= (@colors << rgba).size - 1

      # A gradient from the drawing: ["linear", x1, y1, x2, y2, colours] or
      # ["radial", cx, cy, r, colours], the colours evenly spaced. A colour
      # that does not mix (none) is black, as SVG draws it.
      def gradient_number(g)
        colors = g[:colors].map { color_number(rgba(_1) || BLACK) }.freeze
        entry =
          if g[:gradient] == "radial"
            ["radial", num(g[:cx]), num(g[:cy]), num(g[:r]), colors]
          else
            ["linear", num(g[:x1]), num(g[:y1]), num(g[:x2]), num(g[:y2]), colors]
          end
        @gradient_index[entry] ||= (@gradients << entry.freeze).size - 1
      end

      def font_number(font)
        @font_of.fetch(font) do
          names = Canvas.font(font)
          @font_of[font] = (@font_index[names] ||= (@fonts << names).size - 1)
        end
      end

      def rgba(css) = Canvas.rgba(css)
    end
  end

  Messages.add(:canvas_font,
               en: "A font can name only letters, digits, spaces, hyphens, underscores and dots, like " \
                   "text(\"hi\", font: \"Menlo, monospace\"). You gave %{got}. To use it as it is, draw with " \
                   "renderer: :svg.",
               ja: "書体の名前に使えるのは、文字・数字・空白・ハイフン・下線・点だけです（いまは %{got}）。" \
                   "そのまま使うなら renderer: :svg で描いてください。例：text(\"hi\", font: \"Menlo, monospace\")")
  Messages.add(:canvas_font_long,
               en: "A font name can be at most 100 characters long, like text(\"hi\", font: \"Menlo, monospace\"). " \
                   "You gave a name %{length} characters long. To use it as it is, draw with renderer: :svg.",
               ja: "書体の名前は 100 文字までです（いまは %{length} 文字）。" \
                   "そのまま使うなら renderer: :svg で描いてください。例：text(\"hi\", font: \"Menlo, monospace\")")
  Messages.add(:canvas_font_names,
               en: "A font can list at most 32 names, like text(\"hi\", font: \"Menlo, monospace\"). You gave %{count}. " \
                   "To use them all, draw with renderer: :svg.",
               ja: "1つの書体に並べられる名前は 32 個までです（いまは %{count} 個）。" \
                   "全部使うなら renderer: :svg で描いてください。例：text(\"hi\", font: \"Menlo, monospace\")")
  Messages.add(:canvas_text_long,
               en: "A text can be at most 10,000 characters long for the Canvas renderer, as a browser counts them " \
                   "(most emoji count as 2 or more), and this one is %{length}. Split it into shorter texts, or use the SVG " \
                   "renderer, like show flower, renderer: :svg",
               ja: "Canvas では1つの text に書けるのは 1 万文字までです（ブラウザの数え方で、絵文字の多くは2文字以上。" \
                   "いまは %{length} 文字）。短く分けるか、SVG で描いてください。例：show flower, renderer: :svg")
  Messages.add(:canvas_too_many,
               en: "This picture draws more than 200,000 shapes and groups in one frame (copies counted), too " \
                   "many for the Canvas renderer. Draw fewer, or use the SVG renderer, like show flower, renderer: :svg",
               ja: "この絵は1コマに描くもの（形とまとまり。写しも数える）が 20 万を超えていて、Canvas では描けません。" \
                   "減らすか、SVG で描いてください。例：show flower, renderer: :svg")
  Messages.add(:canvas_too_deep,
               en: "This picture has groups inside groups more than 1,000 deep, too deep for the Canvas renderer. " \
                   "Nest them less, or use the SVG renderer, like show flower, renderer: :svg",
               ja: "この絵はまとまりの入れ子が 1,000 段より深く、Canvas では描けません。" \
                   "入れ子を浅くするか、SVG で描いてください。例：show flower, renderer: :svg")
  Messages.add(:canvas_too_much,
               en: "This picture draws more than 20,000,000 path numbers and text characters in one frame (copies " \
                   "counted), too much for the Canvas renderer. Copy long lines and texts fewer times, or use the SVG " \
                   "renderer, like show flower, renderer: :svg",
               ja: "この絵は1コマに描く量（線の点の数値と文字の数。写しも数える）が 2000 万を超えていて、Canvas では描けません。" \
                   "長い線や文字の写しを減らすか、SVG で描いてください。例：show flower, renderer: :svg")
  Messages.add(:canvas_too_long,
               en: "This picture is %{length} characters long for the Canvas renderer, more than the 20,000,000 " \
                   "it can send. Use fewer or simpler shapes and words, or the SVG renderer, like show flower, renderer: :svg",
               ja: "この絵は Canvas で描くと %{length} 文字になり、送れる 2000 万文字を超えます。" \
                   "形や文字を減らすか、SVG で描いてください。例：show flower, renderer: :svg")
end
