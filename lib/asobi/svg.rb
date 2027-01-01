# frozen_string_literal: true

module Asobi
  # The SVG renderer: it follows a drawing (lib/asobi/drawing.rb) and writes
  # SVG. All the SVG in asobi is in this file.
  #
  # Whole documents look like ink on paper: shapes are black unless they say
  # otherwise, the page is white, and the picture fills the page with a
  # small margin.
  #
  # The pieces are separate so the browser player can use them too: frames
  # are fragments (SVG.fragment, or art.svg) and share one viewBox (SVG.view).
  module SVG
    NAMESPACE = "http://www.w3.org/2000/svg"
    PIXELS = 512 # the larger side of a saved picture, when no paper is given
    PHOTO = "asobi-image-" # the id of a photo's definition: this and the id of its file
    # The characters kept while one page is written, or all the frames of one
    # reel: those of every picture in it (fragment). They take about 1.2 GB. The
    # heaviest example, as a reel of SVG frames, keeps 200,000,000.
    MAX_CHARS = 400_000_000

    module_function

    #   SVG.document(art)                              white page, auto margin
    #   SVG.document(art, on: :black)                  a black page
    #   SVG.document(art, on: nil)                     see-through
    #   SVG.document(art, paper: [800, 800])           centred on 800 x 800 paper
    #   SVG.document(art, grain: true)                 fine grain over it all
    #
    # Boxes and SVG already worked out while writing it are reused, then
    # forgotten (see Asobi::Memo). It stands alone, also when the block of a
    # motion writes it while a reel is made: a reacting part is drawn at rest,
    # and is no part of that reel (Parts).
    def document(art, margin: nil, background: :white, on: background, paper: nil, grain: nil)
      art = Asobi.art(art)
      Parts.during(nil) { Memo.apart { page(Drawing.page(art, margin:, on:, paper:, grain:)) } }
    end

    # The document for a page from Drawing.page.
    def page(page)
      view = page[:view]
      # (Written at once: with photos in it, it is megabytes long.)
      "#{open_tag(view, size: page[:paper])}#{background(view, page[:background])}#{with_photos(fragment(page[:picture]))}" \
        "#{grain(view, page[:grain]) if page[:grain]}</svg>\n"
    end

    # The SVG of one picture, without the <svg> tag around it (what a frame
    # of a reel is).
    #
    # Inside Memo.during, the SVG written for a picture object is written
    # down and handed back the next time the same object is asked for: a
    # trail draws the same pictures frame after frame, and a firework
    # repeats one spark a thousand times. The string is frozen, because the
    # same one is handed out every time.
    #
    # A photo in it is only referred to: with_photos puts the photos in.
    def fragment(node)
      notes = Memo.shelf(:svg) or return Drawing.draw(node, Writer).freeze

      notes.fetch(node) do
        written = Memo.shelf(:written)
        around, written[:now] = written[:now], node
        svg = Drawing.draw(node, Writer).freeze
        written[:now] = around
        written[:all] = room_for!([svg])
        notes[node] = svg
      end
    end

    # How many characters are kept with +parts+ (SVG) on top of what there
    # is; a teaching error when that is too much. A group asks before it puts
    # its parts together: a repeat of a repeat of a repeat is a small string a
    # billion times.
    def room_for!(parts)
      all = parts.sum(Memo.shelf(:written)&.fetch(:all, 0) || 0, &:bytesize)
      raise Messages.error(ArgumentError, :svg_too_long) if all > MAX_CHARS

      all
    end

    # a + b + c ... is a group in a group in a group, and each has all the SVG
    # of the one in it: 5,000 dots, 400 KB on the page, would keep 1.2 GB. So
    # the group being written, once it has its own, lets go of the plain groups
    # in it (+parts+). If another picture asks for one of them (another frame,
    # or a group beside it), it is written again, and then it stays.
    def let_go(parts)
      notes = Memo.shelf(:svg) or return

      written = Memo.shelf(:written)
      askers = Memo.shelf(:askers) # a plain group => the first that let go of it
      parts.each do |part|
        next unless Many.plain?(part) && notes.key?(part) && (askers[part] ||= written[:now]).equal?(written[:now])

        written[:all] -= notes.delete(part).bytesize
      end
    end

    # +svg+ (a whole fragment) with the photos it shows, each one once however
    # often it shows it, or a teaching error when they are too many or too
    # big. They go in last: a fragment is copied into every group around it,
    # and a photo is megabytes.
    def with_photos(svg)
      files = Memo.shelf(:photos)&.keys
      return svg if files.nil? || files.empty?

      ids = svg.scan(/"##{PHOTO}(\w+)"/o).flatten.uniq
      files = files.uniq.select { ids.include?(_1.id) }
      return svg if files.empty?

      ImageFile.check_together(files)
      "<defs>#{files.map { definition_of(_1) }.join}</defs>#{svg}"
    end

    # A photo's definition: as big as photo_size says, around the origin,
    # and not turned yet. How a drawing (an SVG file) stands in that size,
    # when the two are shaped differently, some browsers ask the file and
    # others this <image>: so it says what the file says.
    def definition_of(file)
      w, h = photo_size(file)
      fit = file.kind == :svg ? file.data[/\A<svg [^>]*?preserveAspectRatio="([\w ]*)"/n, 1] : "none"
      %(<image id="#{PHOTO}#{file.id}" x="#{Asobi.fmt(-w / 2.0)}" y="#{Asobi.fmt(-h / 2.0)}" ) +
        %(width="#{Asobi.fmt(w)}" height="#{Asobi.fmt(h)}" #{%(preserveAspectRatio="#{fit}" ) if fit}href="#{file.data_uri}"/>)
    end

    # [width, height] of that definition: the pixels in the file. A drawing
    # has none and may be of any size, so its long side is 1,000 here.
    def photo_size(file)
      size = [file.width, file.height]
      size.reverse! if file.turn > 4 # it lies on its side
      file.kind == :svg ? size.map { _1 * 1000.0 / size.max } : size
    end

    # The viewBox [x, y, width, height] for a box (or a picture): the box
    # plus a margin, or the paper centred on the origin (see Drawing.view).
    def view(box_or_art = nil, margin: nil, paper: nil) = Drawing.view(box_or_art, margin:, paper:)

    def paper_size(paper) = Drawing.paper_size(paper)
    def grain_strength(grain) = Drawing.grain_strength(grain)

    # The opening <svg> tag for a viewBox. +size+ is [width, height] in
    # pixels; by default the larger side is PIXELS.
    def open_tag(view, size: nil)
      _, _, w, h = view
      size ||= begin
        k = PIXELS / [w, h, 1e-9].max
        [w * k, h * k]
      end
      %(<svg xmlns="#{NAMESPACE}" viewBox="#{view.map { Asobi.fmt(_1) }.join(" ")}" ) +
        %(width="#{Asobi.fmt(size[0])}" height="#{Asobi.fmt(size[1])}" ) +
        %(stroke-linejoin="#{Drawing::LINE_JOIN}" stroke-linecap="#{Drawing::LINE_CAP}">)
    end

    # A rectangle of colour covering the viewBox ("" when see-through).
    def background(view, color)
      paint = Color.css(color)
      return "" if %w[none transparent].include?(paint)

      x, y, w, h = view.map { Asobi.fmt(_1) }
      %(<rect x="#{x}" y="#{y}" width="#{w}" height="#{h}" fill="#{Asobi.escape(paint)}"/>)
    end
  end

  module SVG
    # The painter that writes SVG (see Asobi::Drawing for what each method
    # is asked to draw). Each method answers an SVG fragment.
    #
    # SVG's own defaults are asobi's (black fill, no line, line width 1), so
    # nothing is written for them, and a colour on a <g> is inherited by
    # what is inside it, as the drawing asks.
    #
    # Gradients, filters and masks are definitions: each is written inside
    # the picture's own SVG as <defs>, with an id made from its content, so
    # a fragment is complete by itself, equal pictures give equal SVG, and
    # the same definition twice on one page is harmless. A group gathers
    # the <defs> of everything inside it to its start, once each. (Only the
    # photos themselves come later, to a whole fragment: SVG.with_photos.)
    module Writer
      DEFS = %r{<defs>(.*?)</defs>}m
      LETTERS = { move: "M", line: "L", cubic: "C", close: "Z" }.freeze
      ATTRIBUTES = { fill: "fill", stroke: "stroke", stroke_width: "stroke-width", opacity: "opacity" }.freeze
      # A text's origin (see Asobi::Drawing, "Text") as text-anchor and
      # dominant-baseline.
      TEXT_ORIGINS = {
        center: %w[middle central], left: %w[start central], right: %w[end central],
        top: %w[middle text-before-edge], bottom: %w[middle alphabetic],
        top_left: %w[start text-before-edge], top_right: %w[end text-before-edge],
        bottom_left: %w[start alphabetic], bottom_right: %w[end alphabetic]
      }.freeze
      # The numbers a, b, c and d of the matrix that brings a photo the right
      # way up, by its turn (EXIF's 1..8; 6: the camera's top is on the right).
      TURNS = {
        1 => [1, 0, 0, 1], 2 => [-1, 0, 0, 1], 3 => [-1, 0, 0, -1], 4 => [1, 0, 0, -1],
        5 => [0, 1, 1, 0], 6 => [0, 1, -1, 0], 7 => [0, -1, -1, 0], 8 => [0, -1, 1, 0]
      }.freeze

      module_function

      # --- shapes --------------------------------------------------------------

      def circle(r) = %(<circle r="#{Asobi.fmt(r)}"/>)
      def ellipse(rx, ry) = %(<ellipse rx="#{Asobi.fmt(rx)}" ry="#{Asobi.fmt(ry)}"/>)

      def rect(x, y, width, height)
        %(<rect x="#{Asobi.fmt(x)}" y="#{Asobi.fmt(y)}" ) +
          %(width="#{Asobi.fmt(width)}" height="#{Asobi.fmt(height)}"/>)
      end

      def path(commands, fill_rule)
        d = commands.map { |name, *n| [LETTERS[name], *n.map { Asobi.fmt(_1) }].join(" ") }.join(" ")
        rule = fill_rule == :evenodd ? %( fill-rule="evenodd") : ""
        %(<path d="#{d}"#{rule}/>)
      end

      # The point +origin+ of the words at x, y (centred words write neither);
      # spaces kept as written.
      def text(string, size, font, origin, x, y, weight: nil, spacing: nil)
        across, along = TEXT_ORIGINS.fetch(origin)
        at = (x.zero? ? "" : %(x="#{Asobi.fmt(x)}" )) + (y.zero? ? "" : %(y="#{Asobi.fmt(y)}" ))
        %(<text #{at}text-anchor="#{across}" dominant-baseline="#{along}" xml:space="preserve" ) +
          %(font-family="#{Asobi.escape(font)}" font-size="#{Asobi.fmt(size)}") +
          %(#{%( font-weight="#{Asobi.fmt(weight)}") if weight}#{%( letter-spacing="#{Asobi.fmt(spacing)}") if spacing}>) +
          "#{Asobi.escape(string)}</text>"
      end

      # A photo painted in the colour around it: a sheet of that colour, and a
      # mask that lets through as much of it as you can see of the photo: the
      # photo in white. (A mask made of its alpha would need no white, but not
      # every program knows those.) Of a JPG you can see everything.
      def image(file, width, height)
        return rect(-width / 2.0, -height / 2.0, width, height) if file.kind == :jpg

        white = %(<filter color-interpolation-filters="sRGB"><feColorMatrix values="0 0 0 0 1 0 0 0 0 1 0 0 0 0 1 0 0 0 1 0"/></filter>)
        white_id = SVG.id_for(white)
        # A little bigger than the photo, whose own edges are the only ones to see.
        sheet = region(Box.of_rect(width, height, IDENTITY).grow([width, height].max * 0.01 + 0.5))
        mask = %(<mask maskUnits="userSpaceOnUse" #{sheet}><g filter="url(##{white_id})">#{photo(file, width, height)}</g></mask>)
        mask_id = SVG.id_for(mask)
        %(<defs>#{SVG.with_id(white, white_id)}</defs><defs>#{SVG.with_id(mask, mask_id)}</defs>) +
          %(<rect #{sheet} stroke="none" mask="url(##{mask_id})"/>#{frame(width, height)})
      end

      # A photo in its own colours: its definition (SVG.definition_of), turned
      # the right way up and made as big as it should be. (Six digits: a big
      # photo is made much smaller, and three decimals would miss its size.)
      def photo(file, width, height)
        id = Memo.recall(:photos, file) { "#{PHOTO}#{file.id}" }
        w, h = SVG.photo_size(file)
        a, b, c, d = TURNS.fetch(file.turn)
        numbers = [a * width / w, b * height / w, c * width / h, d * height / h].map { format("%.6g", _1) }
        %(<use href="##{id}" transform="matrix(#{numbers.join(" ")} 0 0)"/>)
      end

      # The rectangle of a photo, where a line goes round it, if there is one.
      def frame(width, height) = rect(-width / 2.0, -height / 2.0, width, height).sub("/>", ' fill="none"/>')

      def nothing = ""

      # --- putting together ------------------------------------------------------

      def transformed(matrix, part)
        inner = SVG.fragment(part)
        return inner if inner.empty? || matrix.identity? # (nothing, or a blended picture that did not move: Asobi.transform)

        t =
          if matrix.translation?
            "translate(#{Asobi.fmt(matrix.e)} #{Asobi.fmt(matrix.f)})"
          else
            "matrix(#{[matrix.a, matrix.b, matrix.c, matrix.d, matrix.e, matrix.f].map { Asobi.fmt(_1) }.join(" ")})"
          end
        %(<g transform="#{t}">#{inner}</g>)
      end

      # Around a photo the fill says how to draw it: in its own colours
      # (Style::OWN, which is nothing to write), not at all (outlined: only
      # the line around it is left, so the file need not go in) or painted.
      def styled(style, part)
        return render(style, SVG.fragment(part)) unless part.is_a?(Image)

        case style[:fill]
        when Style::OWN
          style = style.except(:fill)
          inside = Drawing.draw(part, OwnColours)
          style.empty? ? inside : render(style, inside)
        when "none" then render(style, frame(part.w, part.h))
        else render(style, SVG.fragment(part))
        end
      end

      # The painter of a photo in its own colours, as Drawing hands it over.
      module OwnColours
        module_function

        def image(file, width, height) = Writer.photo(file, width, height) + Writer.frame(width, height)
        def nothing = ""
      end

      # Inside a reel, a marker where the part goes (the reel carries its
      # frames, and the player puts the right one in). Anywhere else, the
      # part at rest.
      def reacting(reaction)
        id = Parts.id_for(reaction)
        id ? Parts.marker(id) : SVG.fragment(reaction.rest)
      end

      # A part this frame draws several times (the picture in every slice of
      # a kaleidoscope): a definition, <g id="asobi-...">, and a <use> of it
      # for this copy. The <defs> inside the part go beside the definition,
      # never inside it (DEFS stops at the nearest </defs>), and the group
      # around gathers them all, one of each (group, render), so the picture
      # is written once a frame however many slices show it. A part with a
      # reacting part in it is written out in full: the player puts a frame
      # into each copy of a part's marker (Parts.marker), and a click must
      # land on the copy itself, not on a reference to it.
      def shared(part)
        inside = SVG.fragment(part)
        return inside if inside.empty? || inside.include?("<!--asobi:")

        defs, rest = split_defs(inside)
        body = %(<g>#{rest}</g>)
        id = SVG.id_for(body)
        %(<defs>#{defs.join}#{SVG.with_id(body, id)}</defs><use href="##{id}"/>)
      end

      # The <defs> of the pictures inside are gathered to the front, once each.
      #
      # The slices of a kaleidoscope (style[:tiles], see Drawing.slices?)
      # are added up, not laid over each other: each is drawn with
      # mix-blend-mode plus-lighter, all of them in a group of their own
      # (isolation), which is then laid over what is below as one. Where two
      # windows meet, a pixel the seam crosses is partly in each, and the
      # two parts add up to the whole pixel: no seam shows, whether the
      # picture is solid, see-through or glowing, and whatever the browser
      # does with edges. (Laid over each other, two half-covered pixels
      # leave a quarter of what is below showing: a thin line.)
      def group(style, parts)
        # Deep groups (Many#deep?) from the inside out: each finds the one in it written already.
        if (written = Memo.shelf(:svg)) && parts.any? { Many.plain?(_1) && _1.deep? && !written.key?(_1) }
          Many.inside_out(parts, written) { SVG.fragment(_1) }
        end
        inside = parts.map { SVG.fragment(_1) }
        SVG.room_for!(inside)
        inside = inside.map { added(_1) } if style[:tiles]
        inside = inside.join
        SVG.let_go(parts)
        return "" if inside.empty?

        inside = %(<g style="isolation:isolate">#{inside}</g>) if style[:tiles]
        render(style, inside, hoist: inside.include?("<defs>"))
      end

      # A slice drawn added up: the group of its window (the first
      # clip-path in it, the slice's own: what it shows comes after) gets
      # mix-blend-mode plus-lighter, on that very element, so what is added
      # is the slice already cut by its window. (A window that is not one
      # plain shape is a mask with exact edges instead, laid over as before.)
      def added(slice) = slice.sub(/<g (?=clip-path="url\(#)/, '<g style="mix-blend-mode:plus-lighter" ')

      # --- styles and effects ----------------------------------------------------

      # +inside+ (SVG) drawn in +style+. With +hoist+, the <defs> inside are
      # gathered to the front.
      def render(style, inside, hoist: false)
        plain = !style.key?(:effects) && !style[:fill].is_a?(Hash) && !style[:stroke].is_a?(Hash)
        return "<g#{attributes(style)}>#{inside}</g>" if plain && !hoist

        defs = []
        defs, inside = split_defs(inside) if hoist

        urls = {}.compare_by_identity
        [style[:fill], style[:stroke]].each do |paint|
          next unless paint.is_a?(Hash)

          body = gradient(paint)
          urls[paint] = SVG.id_for(body)
          defs << SVG.with_id(body, urls[paint])
        end
        out =
          if style[:sheet]
            through_window(style, inside, urls, defs)
          elsif !paint?(style)
            inside
          else
            "<g#{attributes(style, urls)}>#{inside}</g>"
          end

        style[:effects]&.each do |effect|
          body, attribute, extra = definition(effect, inside)
          defs.concat(extra) if extra
          id = SVG.id_for(body)
          defs << SVG.with_id(body, id)
          # A tiling window cuts what is inside as one picture (isolation):
          # some browsers (WebKit) would cut each shape inside on its own,
          # and two overlapping shapes would then cover a pixel on the seam
          # more than its share.
          out = %(<g style="isolation:isolate">#{out}</g>) if attribute == "clip-path"
          out = %(<g #{attribute}="url(##{id})">#{out}</g>)
        end
        out = %(<g style="mix-blend-mode:#{style[:blend]}">#{out}</g>) if style[:blend]
        list = defs.uniq
        list.empty? ? out : "<defs>#{list.join}</defs>#{out}"
      end

      # Does the style give any colour, line or opacity?
      def paint?(style) = style.key?(:fill) || style.key?(:stroke) || style.key?(:stroke_width) || style.key?(:opacity)

      # SVG attributes for the colours, lines and opacity of a style. +urls+
      # gives the id of each gradient.
      def attributes(style, urls = nil)
        text = +""
        style.each do |key, value|
          name = ATTRIBUTES[key]
          next unless name

          written =
            case value
            when Numeric then Asobi.fmt(value)
            when Hash then "url(##{urls.fetch(value)})"
            else Asobi.escape(value)
            end
          text << %( #{name}="#{written}")
        end
        text
      end

      # A gradient from the drawing, as <linearGradient> or
      # <radialGradient>, without its id. Its colours are evenly spaced:
      # one <stop> each, from offset 0 to 1.
      def gradient(paint)
        colors = paint[:colors]
        last = colors.size - 1
        stops = colors.each_with_index.map do |color, i|
          %(<stop offset="#{Asobi.fmt(i.fdiv(last))}" stop-color="#{Asobi.escape(color)}"/>)
        end.join
        if paint[:gradient] == "radial"
          return %(<radialGradient gradientUnits="userSpaceOnUse" cx="#{Asobi.fmt(paint[:cx])}" cy="#{Asobi.fmt(paint[:cy])}" ) +
                 %(r="#{Asobi.fmt(paint[:r])}">#{stops}</radialGradient>)
        end

        %(<linearGradient gradientUnits="userSpaceOnUse" x1="#{Asobi.fmt(paint[:x1])}" y1="#{Asobi.fmt(paint[:y1])}" ) +
          %(x2="#{Asobi.fmt(paint[:x2])}" y2="#{Asobi.fmt(paint[:y2])}">#{stops}</linearGradient>)
      end

      # A group's gradient as one sheet: a rectangle of gradient seen through
      # the group's own shape (a mask). Inside the mask only the shape counts,
      # so every gradient there is drawn plain black.
      def through_window(style, inside, urls, defs)
        sheet = style[:sheet]
        box = sheet[:box]
        box = box.grow([box.width, box.height].max * 0.01 + 0.5)
        solid = {}
        style.each do |key, value|
          next if key == :opacity || !ATTRIBUTES.key?(key)

          solid[key] = value.is_a?(Hash) ? "black" : value
        end
        mask = %(<mask maskUnits="userSpaceOnUse" style="mask-type:alpha" #{region(box)}>) +
               %(<g#{attributes(solid)}>#{inside}</g></mask>)
        id = SVG.id_for(mask)
        defs << SVG.with_id(mask, id)
        fade = style[:opacity] ? %( opacity="#{Asobi.fmt(style[:opacity])}") : ""
        %(<rect #{region(box)} fill="url(##{urls.fetch(style[sheet[:paint]])})" mask="url(##{id})"#{fade}/>)
      end

      # [definition without id, the attribute that uses it, other <defs> it
      # needs] for one effect from the drawing on +inside+ (SVG).
      def definition(effect, inside)
        # A window object always makes the same mask (its box and whether it
        # tiles come from it too), so inside Memo.during it is written once:
        # a kaleidoscope's windows are the same in every frame of a reel.
        # (One that shows a photo is written in its own way: see tile.)
        if effect[:effect] == "clip"
          return Memo.recall(:mask, effect[:window]) { mask(effect) } unless effect[:tile]

          photo = Memo.shelf(:photos)&.any? && inside.include?(PHOTO)
          return Memo.recall(photo ? :photo_mask : :mask, effect[:window]) { tile(effect, photo:) }
        end

        area = effect[:area]
        area = area.grow([area.width, area.height].max * 0.05 + 2)
        primitives =
          case effect[:effect]
          when "glow"
            sigma = effect[:size] / 2.0
            tint = effect[:color] ? %(<feFlood flood-color="#{Asobi.escape(effect[:color])}"/><feComposite in2="b" operator="in" result="b"/>) : ""
            %(<feGaussianBlur in="SourceGraphic" stdDeviation="#{Asobi.fmt(sigma)}" result="b"/>#{tint}) +
              %(<feMerge><feMergeNode in="b"/><feMergeNode in="b"/><feMergeNode in="SourceGraphic"/></feMerge>)
          when "blur"
            %(<feGaussianBlur in="SourceGraphic" stdDeviation="#{Asobi.fmt(effect[:amount])}"/>)
          when "shadow"
            %(<feGaussianBlur in="SourceAlpha" stdDeviation="#{Asobi.fmt(effect[:blur] / 2.0)}"/>) +
              %(<feOffset dx="#{Asobi.fmt(effect[:right])}" dy="#{Asobi.fmt(effect[:down])}" result="o"/>) +
              %(<feFlood flood-color="#{Asobi.escape(effect[:color])}" flood-opacity="#{Asobi.fmt(effect[:opacity])}"/>) +
              %(<feComposite in2="o" operator="in"/>) +
              %(<feMerge><feMergeNode/><feMergeNode in="SourceGraphic"/></feMerge>)
          end
        [%(<filter filterUnits="userSpaceOnUse" color-interpolation-filters="sRGB" #{region(area)}>#{primitives}</filter>), "filter"]
      end

      # [what is inside each <defs> of +svg+, +svg+ without them]: what
      # svg.scan(DEFS) and svg.gsub(DEFS, "") answer, in one pass and with
      # no regular expression. Every group of every frame does this, and in
      # a kaleidoscope each slice brings the shared picture's definition
      # along (each fragment is complete by itself): this is 7 times faster.
      def split_defs(svg)
        return [[], svg] unless svg.include?("<defs>")

        found = []
        rest = +""
        at = 0
        while (open = svg.index("<defs>", at)) && (close = svg.index("</defs>", open + 6))
          rest << svg[at...open]
          found << svg[(open + 6)...close]
          at = close + 7
        end
        [found, rest << svg[at..]]
      end

      # A window that tiles (a kaleidoscope's slice) as a <clipPath>:
      # [definition without id, "clip-path", other <defs>]. Its edges are
      # smooth like any other; the slices of one kaleidoscope are added up
      # where they meet (see group), so no seam shows. (A <mask> would not
      # do: in a page Chrome draws its edges smooth even when asked for
      # exact ones, and WebKit cuts a glowing picture's glow short inside
      # it.) A window that is not one plain shape (never so for a
      # kaleidoscope) stays a mask, drawn with exact edges.
      #
      # Chrome cuts with the box around the window too, and smooths its edges
      # as well. Where the box ends on a seam (the window's tip is on the
      # origin, so on the seams straight up, down, left and right) and the
      # whole is turned, that is one time too many: a line showed there. A
      # point beyond the tip, which covers nothing, keeps the box off the
      # seams. Only for a photo: other pictures stay as asobi 0.4 wrote them.
      def tile(effect, photo: false)
        window = SVG.fragment(effect[:window])
        return mask(effect) unless window.match?(%r{\A<(?:path|circle|ellipse|rect) [^<>]*/>\z})

        b = effect[:window_box]
        window = window.sub('Z"/>') { %(Z M #{Asobi.fmt(-b.x0 - b.x1)} #{Asobi.fmt(-b.y0 - b.y1)} Z"/>) } if photo
        [%(<clipPath>#{window}</clipPath>), "clip-path", [].freeze].freeze
      end

      # A clip as a mask: [definition without id, "mask", other <defs> its
      # window needs]. A window that tiles but is not one plain shape (see
      # tile) gets exact edges (crispEdges).
      def mask(effect)
        window = SVG.fragment(effect[:window])
        inner_defs, window = split_defs(window)
        inner_defs.freeze
        window = %(<g shape-rendering="crispEdges">#{window}</g>) if effect[:tile]
        b = effect[:window_box]
        b = b.grow([b.width, b.height].max * 0.05 + 1)
        [%(<mask maskUnits="userSpaceOnUse" style="mask-type:alpha" #{region(b)}>#{window}</mask>), "mask", inner_defs].freeze
      end

      def region(b)
        %(x="#{Asobi.fmt(b.x0)}" y="#{Asobi.fmt(b.y0)}" width="#{Asobi.fmt([b.width, 0.001].max)}" height="#{Asobi.fmt([b.height, 0.001].max)}")
      end
    end
  end

  module SVG
    @ids = {}
    @long = {}
    @long_bytes = 0

    # The definitions that come back again and again (gradients, filters,
    # windows) are a few hundred bytes. A whole picture a kaleidoscope
    # shares is kilobytes, and new in every frame of a motion: those are
    # remembered apart, up to LONG_BYTES in all, so they never pile up to
    # tens of megabytes over a live session.
    LONG = 1024
    LONG_BYTES = 4_000_000

    class << self
      # An id made from the definition itself (FNV-1a, 64 bits): equal
      # definitions get equal ids, different ones (practically) never do.
      # Remembered: short ones up to 4,096 of them, long ones up to
      # LONG_BYTES (the slices of a kaleidoscope ask for the same picture
      # one after another, and a sketch run again draws the same frames).
      def id_for(body)
        return long_id(body) if body.bytesize > LONG

        @ids.clear if @ids.size > 4096
        @ids[body] ||= fnv(body)
      end

      def long_id(body)
        @long.fetch(body) do
          if @long_bytes + body.bytesize > LONG_BYTES
            @long = {}
            @long_bytes = 0
          end
          @long_bytes += body.bytesize
          @long[body] = fnv(body)
        end
      end

      # FNV-1a on 64 bits, worked out in two 32-bit halves so every number
      # stays small (a 64-bit one is a Bignum in Ruby, made anew for every
      # byte): the prime is 2**40 + 0x1b3, so h * prime is h * 0x1b3 +
      # (h << 40). The same ids as byte by byte on 64 bits, about twice as
      # fast, which counts for the picture a kaleidoscope shares, hashed
      # every frame.
      def fnv(body)
        hi = 0xcbf29ce4
        lo = 0x84222325
        body.each_byte do |b|
          lo ^= b
          t = lo * 0x1b3
          hi = (hi * 0x1b3 + (t >> 32) + (lo << 8)) & 0xffffffff
          lo = t & 0xffffffff
        end
        "asobi-#{((hi << 32) | lo).to_s(36)}"
      end

      # The definition with its id in the opening tag.
      def with_id(body, id) = body.sub(/\A<(\w+)/) { %(<#{$1} id="#{id}") }

      # Fine grain over the whole view (+strength+ 0..1), the same each
      # time: a small fragment to put after the picture.
      def grain(view, strength)
        x, y, w, h = view
        frequency = 0.9 * 600 / [w, h, 1e-9].max
        # Dark specks where the noise is high and light specks where it is
        # low, so the page keeps its colour on average, light or dark.
        k = strength * 4
        up = Asobi.fmt(k)
        down = Asobi.fmt(-k)
        half = Asobi.fmt(k / 2)
        body = %(<filter x="0" y="0" width="1" height="1" color-interpolation-filters="sRGB">) +
               %(<feTurbulence type="fractalNoise" baseFrequency="#{Asobi.fmt(frequency.round(4))}" numOctaves="2" seed="7" stitchTiles="stitch" result="n"/>) +
               %(<feColorMatrix in="n" values="0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 #{up} 0 0 0 -#{half}" result="d"/>) +
               %(<feColorMatrix in="n" values="0 0 0 0 1 0 0 0 0 1 0 0 0 0 1 #{down} 0 0 0 #{half}" result="l"/>) +
               %(<feMerge><feMergeNode in="d"/><feMergeNode in="l"/></feMerge></filter>)
        id = id_for(body)
        # Three views wide and tall: when the window's shape differs from the
        # picture's, a browser leaves bars beside it, and those need grain
        # too. Whatever falls outside the page is simply not drawn.
        %(<defs>#{with_id(body, id)}</defs><rect x="#{Asobi.fmt(x - w)}" y="#{Asobi.fmt(y - h)}" ) +
          %(width="#{Asobi.fmt(w * 3)}" height="#{Asobi.fmt(h * 3)}" filter="url(##{id})" style="pointer-events:none"/>)
      end
    end
  end

  Messages.add(:svg_too_long,
               en: "This picture is more than 400,000,000 characters of SVG, too many to write. A repeat of a repeat " \
                   "multiplies its copies: use fewer, like circle.repeat(100).repeat(10)",
               ja: "この絵は SVG で 4 億文字を超え、書ききれません。repeat した物をまた repeat すると、写しは掛け算で" \
                   "増えます。数を減らしてください。例：circle.repeat(100).repeat(10)")
end
