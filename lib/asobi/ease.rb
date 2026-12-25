# frozen_string_literal: true

module Asobi
  # How a motion word goes along its way: the ease: of spin, pulse, sway,
  # orbit, fade, flash, bounce, drift and shift_color (DESIGN.md section 16,
  # "ease:" and "⑤ の細部"). Each name is a way e(x) of going from 0 to 1
  # while x goes from 0 to 1:
  #
  #   :smooth   (1 - cos πx) / 2: slow out, slow in (0.3's out-and-back words)
  #   :linear   x: an even speed (0.3's spin and orbit)
  #   :snap     1 - (1 - min(4x, 1))³: fastest on the beat, there a quarter
  #             of the way in, then still, waiting
  #   :bounce   a ball dropped on the floor (easeOutBounce): there at
  #             x = 0.364, then three bounces back up, to 0.75, 0.9375 and
  #             0.984375, until it stays at 1
  #
  # None goes outside 0 to 1, so an ease never changes a room (D11), a
  # reach or how much a pulse can grow, and no opacity or colour needs
  # cutting back. A word that goes out and comes back takes the ease both
  # ways, each leg from its own start (trip). Without ease: (or with the
  # word's own, :linear for spin and orbit, :smooth for the others but
  # bounce and flash) a word moves exactly as in 0.3.
  #
  # The browser's painter has the same formulas (paint.js, ease and trip).
  module Ease
    NAMES = %i[smooth linear snap bounce].freeze

    # x* of each way, where it is halfway there: e(x*) = 0.5. A sway with
    # an ease starts x*/2 of its loop early, so it is upright at 0 seconds
    # (the middle of a swing, as 0.3's sway is).
    HALF = { smooth: 0.5, linear: 0.5, snap: (1 - Math.cbrt(0.5)) / 4, bounce: Math.sqrt(0.5) / 2.75 }.freeze

    # A line that works, for each word's teaching error.
    EXAMPLES = { spin: "spin(every: 2, ease: :snap)", pulse: "pulse(beats: 1, ease: :bounce)",
                 sway: "sway(by: 10, ease: :bounce)", orbit: "orbit(radius: 40, ease: :smooth)",
                 fade: "fade(every: 2, ease: :linear)", flash: "flash(beats: 1, ease: :smooth)",
                 bounce: "bounce(height: 20, ease: :bounce)", drift: "drift(right: 40, ease: :snap)",
                 shift_color: "shift_color(:navy, :gold, ease: :linear)" }.freeze

    module_function

    # e(x): how far along the way +name+ is at +x+ (0 to 1).
    def at(name, x)
      case name
      when :smooth then (1 - Math.cos(Math::PI * x)) / 2
      when :linear then x
      when :snap then 1 - (1 - [4 * x, 1.0].min)**3
      when :bounce
        y = 2.75 * x
        if y < 1 then y * y
        elsif y < 2 then (y - 1.5)**2 + 0.75
        elsif y < 2.5 then (y - 2.25)**2 + 0.9375
        else (y - 2.625)**2 + 0.984375
        end
      else raise ArgumentError, "asobi has no ease #{name.inspect}"
      end
    end

    # R(p): out and back over a loop (+p+ from 0 to 1), each leg with the
    # ease from its own start. :smooth is 0.3's swell (to 3e-16).
    def trip(name, p) = p < 0.5 ? at(name, 2 * p) : 1 - at(name, 2 * p - 1)

    # An out-and-back word at +p+: trip, or 0.3's swell without an ease.
    def there_and_back(name, p) = name ? trip(name, p) : Asobi.swell(p)

    # x* of +name+ (see HALF).
    def half(name) = HALF.fetch(name)

    # A sway with the ease +name+ at +p+, from -1 to 1: each half of the
    # loop swings one way (a leg of trip), started x*/2 early. :smooth is
    # 0.3's sin 2πp (to 1e-15).
    def sway(name, p) = 2 * trip(name, (p + half(name) / 2) % 1.0) - 1

    # The ease: given to +word+, checked: a name (a Symbol or a String, any
    # case), nil when none was given or when it is the word's own +default+
    # (then the word is exactly as without it). Anything else is a teaching
    # error that lists the names.
    def check(value, word:, default: nil)
      return nil if value.nil?

      key = Anchor.name_of(value)
      unless NAMES.include?(key)
        raise Messages.error(ArgumentError, :bad_ease, word:, names: Anchor.list(NAMES), example: EXAMPLES.fetch(word),
                                                       got: Check.shown(value), hint: Anchor.suggestion(value, NAMES))
      end

      key == default ? nil : key
    end
  end
end
