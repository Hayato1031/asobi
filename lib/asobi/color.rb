# frozen_string_literal: true

module Asobi
  # Colours are plain values: a CSS colour name as a Symbol (:crimson), or a
  # String such as "#ff0066", "hsl(200, 70%, 50%)" or "rgb(10, 20, 30)".
  # This module checks them, writes them the CSS way, and mixes them.
  module Color
    # The CSS named colours (CSS Color Module Level 4), name => [r, g, b].
    NAMES = {
      "aliceblue" => [240, 248, 255], "antiquewhite" => [250, 235, 215], "aqua" => [0, 255, 255],
      "aquamarine" => [127, 255, 212], "azure" => [240, 255, 255], "beige" => [245, 245, 220],
      "bisque" => [255, 228, 196], "black" => [0, 0, 0], "blanchedalmond" => [255, 235, 205],
      "blue" => [0, 0, 255], "blueviolet" => [138, 43, 226], "brown" => [165, 42, 42],
      "burlywood" => [222, 184, 135], "cadetblue" => [95, 158, 160], "chartreuse" => [127, 255, 0],
      "chocolate" => [210, 105, 30], "coral" => [255, 127, 80], "cornflowerblue" => [100, 149, 237],
      "cornsilk" => [255, 248, 220], "crimson" => [220, 20, 60], "cyan" => [0, 255, 255],
      "darkblue" => [0, 0, 139], "darkcyan" => [0, 139, 139], "darkgoldenrod" => [184, 134, 11],
      "darkgray" => [169, 169, 169], "darkgreen" => [0, 100, 0], "darkgrey" => [169, 169, 169],
      "darkkhaki" => [189, 183, 107], "darkmagenta" => [139, 0, 139], "darkolivegreen" => [85, 107, 47],
      "darkorange" => [255, 140, 0], "darkorchid" => [153, 50, 204], "darkred" => [139, 0, 0],
      "darksalmon" => [233, 150, 122], "darkseagreen" => [143, 188, 143], "darkslateblue" => [72, 61, 139],
      "darkslategray" => [47, 79, 79], "darkslategrey" => [47, 79, 79], "darkturquoise" => [0, 206, 209],
      "darkviolet" => [148, 0, 211], "deeppink" => [255, 20, 147], "deepskyblue" => [0, 191, 255],
      "dimgray" => [105, 105, 105], "dimgrey" => [105, 105, 105], "dodgerblue" => [30, 144, 255],
      "firebrick" => [178, 34, 34], "floralwhite" => [255, 250, 240], "forestgreen" => [34, 139, 34],
      "fuchsia" => [255, 0, 255], "gainsboro" => [220, 220, 220], "ghostwhite" => [248, 248, 255],
      "gold" => [255, 215, 0], "goldenrod" => [218, 165, 32], "gray" => [128, 128, 128],
      "green" => [0, 128, 0], "greenyellow" => [173, 255, 47], "grey" => [128, 128, 128],
      "honeydew" => [240, 255, 240], "hotpink" => [255, 105, 180], "indianred" => [205, 92, 92],
      "indigo" => [75, 0, 130], "ivory" => [255, 255, 240], "khaki" => [240, 230, 140],
      "lavender" => [230, 230, 250], "lavenderblush" => [255, 240, 245], "lawngreen" => [124, 252, 0],
      "lemonchiffon" => [255, 250, 205], "lightblue" => [173, 216, 230], "lightcoral" => [240, 128, 128],
      "lightcyan" => [224, 255, 255], "lightgoldenrodyellow" => [250, 250, 210], "lightgray" => [211, 211, 211],
      "lightgreen" => [144, 238, 144], "lightgrey" => [211, 211, 211], "lightpink" => [255, 182, 193],
      "lightsalmon" => [255, 160, 122], "lightseagreen" => [32, 178, 170], "lightskyblue" => [135, 206, 250],
      "lightslategray" => [119, 136, 153], "lightslategrey" => [119, 136, 153], "lightsteelblue" => [176, 196, 222],
      "lightyellow" => [255, 255, 224], "lime" => [0, 255, 0], "limegreen" => [50, 205, 50],
      "linen" => [250, 240, 230], "magenta" => [255, 0, 255], "maroon" => [128, 0, 0],
      "mediumaquamarine" => [102, 205, 170], "mediumblue" => [0, 0, 205], "mediumorchid" => [186, 85, 211],
      "mediumpurple" => [147, 112, 219], "mediumseagreen" => [60, 179, 113], "mediumslateblue" => [123, 104, 238],
      "mediumspringgreen" => [0, 250, 154], "mediumturquoise" => [72, 209, 204], "mediumvioletred" => [199, 21, 133],
      "midnightblue" => [25, 25, 112], "mintcream" => [245, 255, 250], "mistyrose" => [255, 228, 225],
      "moccasin" => [255, 228, 181], "navajowhite" => [255, 222, 173], "navy" => [0, 0, 128],
      "oldlace" => [253, 245, 230], "olive" => [128, 128, 0], "olivedrab" => [107, 142, 35],
      "orange" => [255, 165, 0], "orangered" => [255, 69, 0], "orchid" => [218, 112, 214],
      "palegoldenrod" => [238, 232, 170], "palegreen" => [152, 251, 152], "paleturquoise" => [175, 238, 238],
      "palevioletred" => [219, 112, 147], "papayawhip" => [255, 239, 213], "peachpuff" => [255, 218, 185],
      "peru" => [205, 133, 63], "pink" => [255, 192, 203], "plum" => [221, 160, 221],
      "powderblue" => [176, 224, 230], "purple" => [128, 0, 128], "rebeccapurple" => [102, 51, 153],
      "red" => [255, 0, 0], "rosybrown" => [188, 143, 143], "royalblue" => [65, 105, 225],
      "saddlebrown" => [139, 69, 19], "salmon" => [250, 128, 114], "sandybrown" => [244, 164, 96],
      "seagreen" => [46, 139, 87], "seashell" => [255, 245, 238], "sienna" => [160, 82, 45],
      "silver" => [192, 192, 192], "skyblue" => [135, 206, 235], "slateblue" => [106, 90, 205],
      "slategray" => [112, 128, 144], "slategrey" => [112, 128, 144], "snow" => [255, 250, 250],
      "springgreen" => [0, 255, 127], "steelblue" => [70, 130, 180], "tan" => [210, 180, 140],
      "teal" => [0, 128, 128], "thistle" => [216, 191, 216], "tomato" => [255, 99, 71],
      "turquoise" => [64, 224, 208], "violet" => [238, 130, 238], "wheat" => [245, 222, 179],
      "white" => [255, 255, 255], "whitesmoke" => [245, 245, 245], "yellow" => [255, 255, 0],
      "yellowgreen" => [154, 205, 50]
    }.freeze

    NUMBER = /\s*(-?\d+(?:\.\d+)?|-?\.\d+)\s*/
    HEX = /\A#(\h{3}|\h{4}|\h{6}|\h{8})\z/
    HSL = /\Ahsla?\(#{NUMBER}(?:deg)?,#{NUMBER}%,#{NUMBER}%(?:,#{NUMBER}(%?))?\)\z/i
    RGB = /\Argba?\(#{NUMBER}(%?),#{NUMBER}(%?),#{NUMBER}(%?)(?:,#{NUMBER}(%?))?\)\z/i
    KEYWORDS = %w[none transparent currentcolor].freeze
    KEPT = 4096 # colours css remembers; one more and it starts afresh

    @css = {} # a colour as it was given => as CSS writes it

    module_function

    # A colour value as CSS writes it: "crimson", "#ff0066", "none" ...
    # Unknown colours raise a teaching error.
    #
    # A picture asks for the same few colours in every frame, so the answers
    # are remembered (an error is not). They are frozen, because the next one
    # to ask gets the same String. The String that was given may change
    # later: the Hash keeps a copy of it as its key.
    def css(value)
      return "none" if value.nil? || value == false
      return checked(value) unless value.is_a?(Symbol) || value.instance_of?(String)

      @css[value] || remember(value, checked(value))
    end

    # css of the colour behind a picture (on:). It stays the same while the
    # picture plays, so a value there is told to go behind the picture.
    def background(given)
      return css(given) unless given.is_a?(Value)

      color = given.color? ? given.code : "hsl(#{given.bare.code} * 360, 90, 60)"
      raise Messages.error(TypeError, :value_in_background, got: given.code, color:)
    end

    def remember(value, css)
      @css.clear if @css.size >= KEPT
      @css[value] = css
    end

    # css, worked out.
    def checked(value)
      name = value.to_s.strip
      key = name.downcase.delete("_ ")
      return key.freeze if NAMES.key?(key) || KEYWORDS.include?(key)
      return name.freeze if value.is_a?(String) && (HEX.match?(name) || rgba(name))

      hint = suggestion(key)
      raise Messages.error(ArgumentError, :bad_color, got: Check.shown(value), hint:)
    end

    # [r, g, b, alpha] with r, g, b in 0..255 and alpha in 0..1, or nil.
    def rgba(value)
      text = value.to_s.strip
      key = text.downcase.delete("_ ")
      return [*NAMES[key], 1.0] if NAMES.key?(key)
      return [0, 0, 0, 0.0] if key == "transparent"

      if (m = HEX.match(text))
        digits = m[1]
        digits = digits.chars.map { _1 * 2 }.join if digits.size <= 4
        values = digits.scan(/../).map { _1.to_i(16) }
        return [*values[0, 3], values.size == 4 ? values[3] / 255.0 : 1.0]
      end
      if (m = HSL.match(text))
        r, g, b = hsl_to_rgb(m[1].to_f, m[2].to_f, m[3].to_f)
        return [r, g, b, alpha(m[4], m[5])]
      end
      if (m = RGB.match(text))
        r, g, b = [[m[1], m[2]], [m[3], m[4]], [m[5], m[6]]].map do |number, percent|
          (percent == "%" ? number.to_f * 2.55 : number.to_f).clamp(0, 255).round
        end
        return [r, g, b, alpha(m[7], m[8])]
      end
      nil
    end

    # [r, g, b] (0..255), or nil for "none".
    def rgb(value) = rgba(css(value))&.first(3)

    # Halfway between two colours is mix(a, b, 0.5). Answers "#rrggbb", or
    # "rgba(...)" when the mix is see-through. t at 0 (or less) answers
    # +from+ itself, at 1 (or more) +to+ itself, written the same way.
    #
    # Colours mix in Oklab, a colour space made so that equal steps look
    # equal (Björn Ottosson, 2020; CSS calls it oklab / oklch). Mixing the
    # sRGB numbers instead makes the middle dull: blue and yellow meet in
    # plain gray, red and lime in dark olive.
    #
    # In Oklab a colour is its lightness L and a point (a, b) on a colour
    # wheel; its distance from the centre is chroma (how colourful), its
    # angle the hue. The mix takes L and chroma straight from one end to the
    # other, and turns the hue the short way round, each end's hue counting
    # as much as that end is colourful. So the middle of two vivid colours
    # stays vivid, even of opposite ones (cyan and hotpink meet in violet,
    # not gray: a straight line across the wheel would pass near its gray
    # centre), and a gray end only fades the other colour in or out (white
    # to navy stays blue all the way). Whatever falls outside the colours a
    # screen can show is clamped into them, channel by channel.
    #
    # See-through colours mix the way CSS mixes them (premultiplied): a
    # colour counts as much as it is opaque, and the opacity itself goes in
    # a straight line. So :transparent to :red is red, fading in; it never
    # passes through black.
    def mix(from, to, t) = written(*mix_rgba(from, to, t))

    # The mix as [r, g, b, alpha] before written rounds it (r, g, b from
    # 0.0 to 255.0; an end as rgba gives it). Internal: the browser's
    # painter mixes the same way, and test/formula_test.rb compares the two.
    def mix_rgba(from, to, t)
      a, b = [from, to].map do |color|
        css = css(color)
        rgba(css == "currentcolor" ? "black" : css) || # as the reel has it (Canvas.rgba)
          raise(Messages.error(ArgumentError, :bad_color, got: color.inspect, hint: ""))
      end
      t = t.to_f
      return a if t <= 0.0
      return b if t >= 1.0

      alpha = a[3] + (b[3] - a[3]) * t
      wa = (1 - t) * a[3] # each end counts as much as it is opaque
      wb = t * b[3]
      wa, wb = 1 - t, t unless wa + wb > 0 # both fully see-through
      la, ca, ha = lch(*oklab_of(*a))
      lb, cb, hb = lch(*oklab_of(*b))
      l = (wa * la + wb * lb) / (wa + wb)
      c = (wa * ca + wb * cb) / (wa + wb)
      turn = hb - ha # the short way round
      turn -= 2 * Math::PI if turn > Math::PI
      turn += 2 * Math::PI if turn <= -Math::PI
      pull = wa * ca + wb * cb
      h = pull.positive? ? ha + turn * wb * cb / pull : ha
      [*rgb_of(l, c * Math.cos(h), c * Math.sin(h)), alpha]
    end

    # A colour as [L, a, b] in Oklab: L from 0 (black) to 1 (white), a and
    # b a point on the colour wheel (gray at 0, 0). nil for "none".
    def oklab(value)
      found = rgba(css(value))
      found && oklab_of(*found)
    end

    # Oklab of r, g, b (0..255): sRGB, then linear light, then the LMS
    # cone responses, then Oklab. (The numbers are Ottosson's.)
    def oklab_of(r, g, b, _alpha = nil)
      r = linear(r / 255.0)
      g = linear(g / 255.0)
      b = linear(b / 255.0)
      l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
      m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
      s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
      [0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
       1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
       0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s]
    end

    # The way back: [r, g, b] (0.0..255.0) of an Oklab colour, each channel
    # clamped to what a screen shows.
    def rgb_of(lightness, a, b)
      l = (lightness + 0.3963377774 * a + 0.2158037573 * b)**3
      m = (lightness - 0.1055613458 * a - 0.0638541728 * b)**3
      s = (lightness - 0.0894841775 * a - 1.2914855480 * b)**3
      [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
       -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
       -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s].map { encoded(_1.clamp(0.0, 1.0)) * 255 }
    end

    # [L, chroma, hue in radians] of an Oklab colour.
    def lch(lightness, a, b) = [lightness, Math.hypot(a, b), Math.atan2(b, a)]

    # sRGB's curve: from a stored value (0..1) to linear light, and back.
    def linear(c) = c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055)**2.4
    def encoded(c) = c <= 0.0031308 ? 12.92 * c : 1.055 * c**(1 / 2.4) - 0.055

    # "#rrggbb" for an opaque colour, "rgba(r, g, b, alpha)" otherwise.
    def written(r, g, b, alpha)
      return format("#%02x%02x%02x", r.round, g.round, b.round) if alpha >= 1.0

      "rgba(#{r.round}, #{g.round}, #{b.round}, #{Asobi.fmt(alpha)})"
    end

    # hue in degrees (0..360), saturation and lightness in 0..100. This is
    # how CSS writes it, so css is told, and does not check it again.
    def hsl(hue, saturation = 70, lightness = 50)
      unless Check.plain?(hue) && Check.plain?(saturation) && Check.plain?(lightness)
        return Value.hsl(hue, saturation, lightness) if Value.any?(hue, saturation, lightness)

        { hue:, saturation:, lightness: }.each do |name, v|
          Check.number(v, word: :hsl, name:, example: "hsl(200, 70, 50)")
        end
      end
      h = Asobi.fmt(hue % 360)
      s = Asobi.fmt(saturation.clamp(0, 100))
      l = Asobi.fmt(lightness.clamp(0, 100))
      text = "hsl(#{h}, #{s}%, #{l}%)"
      remember(text, -text) unless @css.key?(text)
      text
    end

    def hsl_to_rgb(h, s, l)
      h = (h % 360) / 360.0
      s = (s / 100.0).clamp(0.0, 1.0)
      l = (l / 100.0).clamp(0.0, 1.0)
      return [(l * 255).round] * 3 if s.zero?

      q = l < 0.5 ? l * (1 + s) : l + s - l * s
      p = 2 * l - q
      [h + 1 / 3.0, h, h - 1 / 3.0].map do |t|
        t += 1 if t.negative?
        t -= 1 if t > 1
        v =
          if t < 1 / 6.0 then p + (q - p) * 6 * t
          elsif t < 1 / 2.0 then q
          elsif t < 2 / 3.0 then p + (q - p) * (2 / 3.0 - t) * 6
          else p
          end
        (v * 255).round
      end
    end

    def alpha(number, percent)
      return 1.0 unless number

      (percent == "%" ? number.to_f / 100 : number.to_f).clamp(0.0, 1.0)
    end

    def suggestion(key)
      return "" if key.empty? || key.length > 40 || !defined?(DidYouMean::SpellChecker) # (no name is that long, and looking takes long)

      found = DidYouMean::SpellChecker.new(dictionary: NAMES.keys).correct(key).first
      found ? Messages.text(:did_you_mean, name: found) : ""
    end
  end
end

module Asobi
  # A gradient, used as a colour:  colored(from: :gold, to: :crimson).
  #
  # +angle+ is in degrees, clockwise: 0 flows from top to bottom, 90 from
  # right to left (the gradient turned a quarter clockwise). +around+ makes
  # it flow from the centre outwards instead. Where it starts and ends is
  # worked out when drawing, from the box of the picture it paints (see
  # Asobi::Drawing.gradient).
  Gradient = Data.define(:from, :to, :angle, :around) do
    def self.make(from, to, angle, around)
      Asobi::Check.number(angle, word: :colored, name: :angle, example: "colored(from: :gold, to: :crimson, angle: 90)")
      new(Asobi::Color.css(from), Asobi::Color.css(to), Asobi::Gradient.tidy(angle.to_f % 360), around ? true : false)
    end

    def self.tidy(degrees)
      rounded = degrees.round(9)
      rounded = 0.0 if rounded.zero? || rounded == 360.0
      rounded
    end

    # The same gradient seen through +matrix+ (only its turning and
    # stretching matter).
    def through(matrix)
      return self if around

      radians = angle * Math::PI / 180
      x, y = matrix.linear.apply(-Math.sin(radians), Math.cos(radians))
      return self if x.abs < 1e-12 && y.abs < 1e-12

      turned = Math.atan2(-x, y) * 180 / Math::PI
      with(angle: Asobi::Gradient.tidy(turned % 360))
    end
  end
end
