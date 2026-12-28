# frozen_string_literal: true

module Asobi
  # What the effects (glow, blur, shadow, clip, blend) mean, whatever draws
  # them: how they are stored on a picture, how they move with it, and how
  # far they reach outside it. How to draw them is each renderer's business
  # (lib/asobi/svg.rb draws them with SVG filters and masks).
  #
  # An effect lives in a style under :effects, an ordered Hash:
  #   glow:   { size:, color: }   color nil: the picture's own colours
  #   blur:   amount
  #   shadow: { right:, down:, blur:, color:, opacity: }
  #   clip:   a picture (the window, in the same coordinates)
  #   blend:  "screen", "multiply" ...
  #
  # The order of the Hash is the order they were written in: the first one
  # is applied first (innermost), except blend, which is always outermost.
  module Effects
    # A glow, blur or shadow of a group whose pictures were then moved by
    # +matrix+ (only its turning and stretching), which stretches one way
    # more: +value+ is as it was written, and is stretched with the group,
    # as that of one picture is (which stays inside its Transformed). See
    # Drawing.unstretched. No number says how far such a blur goes.
    Stretched = Data.define(:value, :matrix)

    BLENDS = %w[normal screen multiply overlay lighten darken difference].freeze

    module_function

    # +effects+ with +key+ set to +value+ (moved to the end: it is the
    # latest word).
    def put(effects, key, value)
      return { key => value }.freeze unless effects

      effects.reject { |k, _| k == key }.merge(key => value).freeze
    end

    # Are two equal +effects+ (or nils) applied in the same order? Where the
    # blend stands does not matter: it is outermost.
    def same_order?(a, b) = a.nil? || a.size < 2 || a.equal?(b) || a.keys - [:blend] == b.keys - [:blend]

    # +node+ without the effect +key+ wherever it sits directly on it (not
    # inside a Many): so the same effect given again replaces the old one.
    def strip(node, key)
      case node
      when Transformed then Transformed.new(strip(node.art, key), node.matrix)
      when Styled
        effects = node.style[:effects]
        return node unless effects

        inner = strip(node.art, key)
        rest = effects.reject { |k, _| k == key }
        style = rest.empty? ? node.style.except(:effects) : node.style.merge(effects: rest.freeze)
        style.empty? ? inner : Styled.new(inner, style)
      when ValuePart then node.stripped(key)
      else node
      end
    end

    # The effects of a Many after its pictures are moved by +matrix+.
    def transform(effects, matrix)
      effects.to_h do |key, value|
        changed =
          case key
          when :glow, :blur, :shadow then resize(key, value, matrix.linear)
          when :clip then Asobi.transform(value, matrix)
          else value
          end
        [key, changed.frozen? ? changed : changed.freeze]
      end.freeze
    end

    # A glow, blur or shadow under +matrix+: other numbers, or Stretched.
    def resize(key, value, matrix)
      value, matrix = value.value, matrix * value.matrix if value.is_a?(Stretched)
      return Stretched.new(value:, matrix:) unless matrix.even? || matrix.flat?

      k = matrix.stretch
      case key
      when :glow then value.merge(size: value[:size] * k)
      when :blur then value * k
      else
        right, down = matrix.apply(value[:right], value[:down])
        value.merge(right: right, down: down, blur: value[:blur] * k)
      end
    end

    # How far each effect reaches outside the picture.
    def spill(key, value)
      case key
      when :glow then value[:size] * 1.5
      when :blur then value * 3.0
      when :shadow then value[:blur] * 1.5
      else 0.0
      end
    end

    # The box of a picture with its effects, given its plain box under m.
    def grow(box, effects, m)
      return box unless effects

      effects.each do |key, value|
        break if box.nil?

        value, n = value.is_a?(Stretched) ? [value.value, m * value.matrix] : [value, m]
        box =
          case key
          when :glow, :blur then box.grow_under(n, spill(key, value))
          when :shadow
            dx, dy = n.linear.apply(value[:right], value[:down])
            Box.union([box, box.moved(dx, dy).grow_under(n, spill(key, value))])
          when :clip then intersect(box, value.box(m))
          else box
          end
      end
      box
    end

    # Where two boxes overlap (nil when they do not, or either is nil). Where
    # only a letter may be, out of its box, that is a point: the one of +a+
    # nearest to it, so nothing else makes room for it. (Nearest to the letters
    # in the box +b+ itself, when some may be there: what +b+ has room for
    # beside its box moves no picture.)
    def intersect(a, b)
      return nil unless a && b

      x0 = [a.x0, b.x0].max
      y0 = [a.y0, b.y0].max
      x1 = [a.x1, b.x1].min
      y1 = [a.y1, b.y1].min
      words = intersect(a.whole, b.whole) if a.words || b.words
      if x0 > x1 || y0 > y1
        return nil unless words

        near = intersect(a.whole, Box.new(b.x0, b.y0, b.x1, b.y1)) || words
        x0 = x1 = near.cx.clamp(a.x0, a.x1)
        y0 = y1 = near.cy.clamp(a.y0, a.y1)
      end
      Box.new(x0, y0, x1, y1).with_words(words)
    end
  end
end
