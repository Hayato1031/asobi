# frozen_string_literal: true

module Asobi
  # A picture in motion: a function from time (in seconds) to a picture.
  #
  #   wobble = Asobi.motion(2) { |seconds| circle.move(right: Math.sin(seconds * Math::PI) * 10) }
  #   wobble.at(0.5)          the picture half a second in
  #   wobble.every            2.0, the seconds until it is back where it started
  #   wobble.frames(fps: 30)  one loop of pictures, lazily
  #
  # There is no frame counter and no state: the same time always gives the
  # same picture, so playing can start (or restart) anywhere.
  #
  # A Motion understands every word a picture does (move, colored, repeat,
  # in_ring, on, beside ...), applied at every moment, and every motion word
  # (spin, pulse ...) too:
  #
  #   flower.spin(every: 8).pulse(every: 1).colored(:crimson).repeat(6).in_ring
  #
  # Pictures and motions mix freely: ring.on(dot.pulse) and [dot, dot.spin]
  # are motions as well.
  class Motion
    include Art

    # Combined loops longer than this give way to their longest part.
    LONGEST = 60
    # How close two periods may be and still count as the same (seconds).
    TOLERANCE = Rational(1, 10_000)

    # Asobi::Motion.new(2) { |seconds| picture }
    def initialize(every = 1.0, &block)
      unless block
        raise Messages.error(ArgumentError, :need_block, word: :motion,
                                                         example: "Asobi.motion(2) { |seconds| circle.rotate(seconds * 180) }")
      end

      setup(Motion.seconds(every, :motion, :every, "Asobi.motion(2) { |seconds| ... }"), block, nil, nil)
    end

    # Seconds until the motion is back where it started (a positive Float).
    attr_reader :every

    # For a motion that goes out and comes back (pulse, sway, fade, bounce,
    # drift, shift_color): the seconds into the loop where it is farthest
    # from where it started. nil for a motion that goes one way round
    # (spin, orbit, animate), and whenever asobi cannot be sure.
    #
    # A reaction that follows a value (flower.pulse.by(:mic)) uses it: louder
    # means farther out, so its frames run from the start to here only.
    #
    # Picture words keep it (flower.pulse.colored(:red) is still out and
    # back). Motions put together keep it only when they all have the same
    # loop and the same farthest moment; otherwise it is nil (see
    # Motion.shared_peak).
    attr_reader :peak

    # True when the motion has a flash in it (flash jumps bright the moment
    # it starts, so it cannot follow a value: see Reaction#by). Carried like
    # peak, but kept by every way of putting motions together: one flash
    # anywhere makes it true. Internal.
    attr_reader :flashes

    # The picture at +seconds+ (any number; it repeats every +every+ seconds).
    def at(seconds = 0)
      Check.number(seconds, word: :at, name: :seconds, example: "motion.at(0.5)")
      Motion.quietly(@seed) { Motion.node_at(@function.call(seconds.to_f), seconds.to_f) }
    end

    # The picture at the very end of one loop. It looks like at(every),
    # which is back at the start, except that every word is at the end of
    # its loop: your own animate block gets t = 1.0 instead of 0.0. A
    # reaction that follows a value shows it as its last frame (value 1.0).
    def at_end
      Thread.current[LOOP_END] = true
      at(every)
    ensure
      Thread.current[LOOP_END] = nil
    end

    # The Thread.current slot that at_end sets while it works.
    LOOP_END = :asobi_loop_end

    # One loop of pictures, evenly spaced over +every+ seconds, computed only
    # when asked for. There are every * fps of them (at least one).
    def frames(fps: 30)
      Motion.seconds(fps, :frames, :fps, "frames(fps: 30)")
      count = [(every * fps).round, 1].max
      (0...count).lazy.map { |i| at(every * i / count) }
    end

    def to_art = self

    def inspect = "#<Asobi::Motion every #{Asobi.fmt(every)}s>"
    alias to_s inspect

    # The room the motion needs: the box around its pictures over one loop.
    # (Worked out like a reel: see Asobi::Memo.)
    def bounds
      n = [[(every * 30).round, 1].max, 240].min
      boxes = Memo.during { Array.new(n) { |i| at(every * i / n).box(IDENTITY) } }
      Box.union(boxes) || Box.new(0.0, 0.0, 0.0, 0.0)
    end

    # A motion is not one picture: this answers a teaching error. (So do
    # the words that draw one picture, such as to_svg: they ask Asobi.art,
    # which refuses a motion with the same hint.)
    def box(_matrix = IDENTITY) = raise(Motion.not_a_picture(self))

    # A page that plays by itself:  flower.spin.save("flower.html")
    def save(path, **options)
      unless File.extname(path.to_s).downcase == ".html"
        raise Messages.error(ArgumentError, :bad_motion_save, path: path.to_s.inspect)
      end

      reel = Motion.reel
      raise Messages.error(NameError, :no_reel, path: path.to_s.inspect) unless reel

      reel.save(self, path, **options)
    end

    # --- the words of Asobi::Many, at every moment -------------------------

    %i[in_row in_column in_grid in_ring in_fan in_spiral scattered change_each].each do |word|
      define_method(word) do |*args, **options, &block|
        changed = Motion.combine([self]) { |(node)| Many.of(node).public_send(word, *args, **options, &block) }
        changed.at(0) # say what is wrong now, not when playing
        changed
      end
    end

    # Each one, in turn, on its own. The last motion word is done by each
    # picture of the group separately, around that picture's own centre
    # (the middle of its box before the word moves it), and each starts
    # +gap+ seconds after the one before. By default the loop is shared out
    # evenly, which makes a wave.
    #
    # So with one_by_one, pulse grows each dot in place, spin turns each one
    # where it stands, sway rocks each one. Words that only move or colour
    # (bounce, drift, orbit, fade, shift_color) look the same either way,
    # only staggered. Without one_by_one the word acts on the whole group
    # around the origin: ring.pulse breathes, ring.spin turns the ring.
    # Your own animate block also gets each picture as if it sat alone at
    # the origin, and its answer is put back in place.
    #
    # On a single picture one_by_one changes nothing.
    #
    #   dot.repeat(12).in_ring.pulse(every: 1).one_by_one
    def one_by_one(gap_ = nil, gap: gap_)
      Check.number(gap, word: :one_by_one, name: :gap, example: "one_by_one(gap: 0.1)", min: 0) unless gap.nil?
      raise Messages.error(ArgumentError, :no_motion_word) unless @stagger

      @stagger.call(gap.nil? ? :even : gap.to_f)
    end

    # Earlier moments drawn under this one: the picture +gap+, 2 * +gap+ ...
    # seconds ago, each fainter than the last. +gap+ is a short moment
    # (TRAIL_GAP seconds) unless given.
    #   flower.spin.trail, dot.orbit.trail(count: 8, gap: 0.03)
    #
    # Every frame of a trail draws count + 1 moments, but most of them were
    # drawn before: with the default gap, the copy 2 frames back is the
    # frame 2 frames back. So the moments are asked through Memo.at, which
    # reuses a moment already worked out while the same reel is built.
    #
    # Memo.at only reuses a moment for exactly the same number of seconds,
    # and arithmetic with fractions of a second is a hair off: the frame
    # at 3.0 * 7 / 90 and the copy at 3.0 * 9 / 90 - 1 / 15.0 are both
    # meant to be 7/30 of a second, but are not quite the same number. So
    # with the default gap, every time the trail draws is first rounded to
    # the nearest billionth of a second (which never shows), and the two
    # become one moment. A gap you write yourself is used exactly as
    # written, and so are the times it gives.
    def trail(count_ = nil, count: count_ || 5, gap: nil)
      n = Check.whole(count, word: :trail, name: :count, example: "trail(count: 5, gap: 0.1)", min: 1)
      tidy = gap.nil?
      gap = tidy ? TRAIL_GAP : Check.number(gap, word: :trail, name: :gap, example: "trail(count: 5, gap: 0.1)", min: 0)
      source = self
      flashes = @flashes
      stagger = @stagger && ->(g) { source.stagger_by(g).trail(count: n, gap: tidy ? nil : gap) }
      # (no peak: the earlier moments drawn under it are never at rest)
      moment = ->(seconds) { Memo.at(source, tidy ? seconds.round(9) : seconds) }
      Motion.build(every, stagger:, flashes:) do |t|
        layers = n.downto(1).map do |k|
          fade = (TRAIL_FIRST - (TRAIL_FIRST - TRAIL_FAINTEST) * (k - 1) / [n - 1, 1].max).round(6)
          Asobi.restyle(moment.call(t - k * gap)) { |s| s.merge(opacity: ((s[:opacity] || 1.0) * fade).round(6)) }
        end
        Many.new(layers + [moment.call(t)])
      end
    end

    # Two frames at 30 frames a second. Frames are 1/30 second apart, so
    # each copy of a trail is a moment some frame shows anyway, and is
    # worked out only once (see trail).
    TRAIL_GAP = 1 / 15.0
    TRAIL_FIRST = 0.5     # the most recent copy
    TRAIL_FAINTEST = 0.1  # the oldest copy

    # --- building ----------------------------------------------------------

    class << self
      # A Motion without the checks, for asobi's own words. +stagger+ is a
      # proc(gap) that rebuilds this motion with its last word staggered.
      # +peak+ is the seconds where it is farthest out (see Motion#peak);
      # +flashes+ is true when it has a flash in it (see Motion#flashes).
      def build(every, stagger: nil, peak: nil, flashes: false, &function)
        allocate.tap { _1.send(:setup, every.to_f, function, stagger, peak, flashes) }
      end

      # Like Asobi.art, but a Motion (or anything that becomes one) is
      # answered as it is instead of being refused.
      def reach(object, as: nil)
        return object if object.is_a?(Motion)
        return combine([as]) { |(shape)| reach(object, as: shape) } if as.is_a?(Motion)

        original = object
        16.times do
          return object if object.is_a?(Node) || object.is_a?(Motion)

          built_in = Convert.call(object, as)
          return built_in if built_in
          unless object.respond_to?(:to_art)
            raise Messages.error(TypeError, :not_art, thing: Asobi.send(:describe, original))
          end

          object = object.to_art
        end
        raise Messages.error(TypeError, :to_art_loop, thing: Asobi.send(:describe, original))
      end

      # The picture +thing+ shows at +seconds+.
      def node_at(thing, seconds)
        found = reach(thing)
        found.is_a?(Motion) ? found.at(seconds) : found
      end

      # Several parts (pictures or motions) made into one with +block+,
      # which gets the parts' pictures at each moment. A motion if any part
      # is one.
      def combine(parts, &block)
        motions = parts.grep(Motion).uniq(&:__id__)
        return block.call(parts) if motions.empty?

        staggerable = motions.select(&:staggerable?)
        stagger =
          if staggerable.size == 1
            chosen = staggerable.first
            lambda do |gap|
              staggered = chosen.stagger_by(gap)
              combine(parts.map { _1.equal?(chosen) ? staggered : _1 }, &block)
            end
          end
        peak = shared_peak(motions.map { [_1.every, _1.peak] })
        build(lcm_period(motions.map(&:every)), stagger:, peak:, flashes: motions.any?(&:flashes)) do |t|
          block.call(parts.map { _1.is_a?(Motion) ? _1.at(t) : _1 })
        end
      end

      # A motion word: +effect+ gets a picture and the phase (0.0 up to 1.0)
      # and answers that picture at that point of the loop. +farthest+ is
      # the phase where the word is farthest out, for a word that goes out
      # and comes back (pulse: 0.5), or nil for one that goes one way round.
      def word(receiver, period, farthest: nil, flash: false, &effect)
        source = reach(receiver)
        period = period.to_f
        every = source.is_a?(Motion) ? lcm_period([source.every, period]) : period
        loops = [[period, farthest && period * farthest]]
        loops << [source.every, source.peak] if source.is_a?(Motion)
        peak = shared_peak(loops)
        flashes = flash || (source.is_a?(Motion) && source.flashes)
        make = lambda do |gap|
          # Staggered, the pictures are never all at rest at once: no peak.
          build(every, stagger: gap ? nil : make, peak: gap ? nil : peak, flashes:) do |t|
            node = source.is_a?(Motion) ? source.at(t) : source
            if gap && node.is_a?(Many) && node.size > 1
              step = gap == :even ? period / node.size : gap
              items = node.items.each_with_index.map do |item, i|
                on_its_own(item, t) { |alone| effect.call(alone, phase(t - i * step, period)) }
              end
              Many.new(items, node.style)
            else
              node_at(effect.call(node, phase(t, period)), t)
            end
          end
        end
        make.call(nil)
      end

      # +item+ moved so the centre of its box is at the origin, changed by
      # the block, then moved back: the change happens around its own centre.
      def on_its_own(item, t)
        box = item.box(IDENTITY)
        return node_at(yield(item), t) unless box

        x = box.cx
        y = box.cy
        alone = Asobi.transform(item, Affine.translate(-x, -y))
        Asobi.transform(node_at(yield(alone), t), Affine.translate(x, y))
      end

      # Where in its loop a motion of +period+ is at time +t+: 0.0 up to 1.0.
      # Exactly at the end of a loop it is 0.0 (back at the start), or 1.0
      # while at_end is at work.
      def phase(t, period)
        q = t / period
        f = q - q.floor
        return f unless f < 1e-9 || f > 1 - 1e-9

        q.positive? && Thread.current[LOOP_END] ? 1.0 : 0.0
      end

      # The farthest moment that motions put together share, from their
      # [every, peak] pairs: the peak when every one of them goes out and
      # comes back with the same loop and the same farthest moment, else
      # nil (then a reaction uses the whole loop, which is always right).
      def shared_peak(loops)
        every, peak = loops.first
        return nil if peak.nil?

        same = loops.all? { |e, p| p && (e - every).abs < 1e-9 && (p - peak).abs < 1e-9 }
        same ? peak : nil
      end

      # The least common multiple of the periods, worked out in fractions;
      # the longest one when that would be more than a minute.
      def lcm_period(periods)
        fractions = periods.map { _1.to_r.rationalize(TOLERANCE) }
        lcm = fractions.reduce do |a, b|
          Rational(a.numerator.lcm(b.numerator), a.denominator.gcd(b.denominator))
        end
        lcm > LONGEST ? periods.max.to_f : lcm.to_f
      end

      # A number of seconds (more than 0), or a teaching error.
      def seconds(value, word, name, example)
        Check.number(value, word:, name:, example:, min: 0)
        unless value.positive?
          raise Messages.error(ArgumentError, :need_positive, word:, name:, example:, got: value.inspect)
        end

        value.to_f
      end

      # The loop of a motion word in seconds: +every+ (seconds; the word's
      # +default+ when nil), or +beats+ at the tempo now (see Asobi::Tempo),
      # never both. +example+ shows every:, +in_beats+ shows beats:.
      #   Motion.period(:spin, nil, 8, 4, "spin(every: 4)", "spin(beats: 8)")   # 4.0 at 120 bpm
      def period(word, every, beats, default, example, in_beats)
        return seconds(every.nil? ? default : every, word, :every, example) if beats.nil?
        unless every.nil?
          raise Messages.error(ArgumentError, :every_and_beats, word:, every: every.inspect, beats: beats.inspect,
                                                                 example: in_beats)
        end

        Tempo.seconds(beats, word:, name: :beats, example: in_beats)
      end

      # The size of a picture or motion, as a Box (nil when empty).
      def extent(thing)
        found = reach(thing)
        found.is_a?(Motion) ? found.bounds : found.box(IDENTITY)
      end

      def not_a_picture(motion) = Messages.error(TypeError, :motion_not_picture, thing: motion.inspect)

      # The Reel writer, when it is loaded.
      def reel
        defined?(Asobi::Reel) && Asobi::Reel.respond_to?(:save) ? Asobi::Reel : nil
      end

      # Run +block+ with seedless randomness drawn from +seed+, starting
      # from the first call each time, and put things back afterwards. So a
      # motion that scatters at every moment scatters the same way at every
      # moment, and sampling it never disturbs anything else. (The session
      # seed stays as it is: seedless noise is the same inside and out.)
      def quietly(seed, &) = Asobi::Random.drawing_from(seed, &)
    end

    def staggerable? = !@stagger.nil?

    # This motion with its last word staggered (see one_by_one).
    def stagger_by(gap) = @stagger.call(gap)

    private

    def setup(every, function, stagger, peak, flashes = false)
      @every = every
      @function = function
      @stagger = stagger
      @peak = peak
      @flashes = flashes
      # Each motion takes one seed from the run's random sequence when it is
      # made, so it is the same in every evaluation of the same sketch.
      @seed = ::Random.new(Asobi::Random.next_seed).rand(1 << 64)
    end
  end

  # A picture in motion from a block that gets the time in seconds.
  #   Asobi.motion(2) { |seconds| circle.rotate(seconds * 180) }
  def self.motion(every = 1.0, &) = Motion.new(every, &)

  # --- the motion words, on every picture (and every motion) ---------------
  #
  # Each takes its loop in seconds (every:, or the first number where that
  # is the loop) or in beats at the tempo (beats:, see Asobi::Tempo), not
  # both:  flower.spin(every: 4), flower.spin(4), flower.spin(beats: 8).
  # Beats become seconds when the word is called, so write bpm first.
  module Art
    # Turn round and round, once every +every+ seconds.
    def spin(every_ = nil, every: nil, beats: nil, clockwise: true)
      period = Motion.period(:spin, every.nil? ? every_ : every, beats, 4, "spin(every: 4)", "spin(beats: 8)")
      sign = clockwise ? 1 : -1
      Motion.word(self, period) { |art, p| Asobi.transform(art, Affine.rotate(sign * 360.0 * p)) }
    end

    # Grow to +to+ times the size and back.
    def pulse(every_ = nil, every: nil, beats: nil, to: 1.2)
      period = Motion.period(:pulse, every.nil? ? every_ : every, beats, 1, "pulse(every: 1, to: 1.2)", "pulse(beats: 1)")
      Check.number(to, word: :pulse, name: :to, example: "pulse(every: 1, to: 1.2)", min: 0)
      Motion.word(self, period, farthest: 0.5) do |art, p|
        Asobi.transform(art, Affine.scale(1 + (to - 1) * Asobi.swell(p)))
      end
    end

    # Rock +by+ degrees one way, then the other.
    def sway(every_ = nil, every: nil, beats: nil, by: 10)
      period = Motion.period(:sway, every.nil? ? every_ : every, beats, 2, "sway(every: 2, by: 10)", "sway(beats: 4)")
      Check.number(by, word: :sway, name: :by, example: "sway(every: 2, by: 10)")
      # farthest a quarter of the way in, then back, then the other way
      Motion.word(self, period, farthest: 0.25) do |art, p|
        Asobi.transform(art, Affine.rotate(by * Math.sin(2 * Math::PI * p)))
      end
    end

    # Go round a circle of +radius+ (clockwise from the top). Without
    # radius:, twice the picture's size (its larger side).
    def orbit(radius_ = nil, radius: radius_, every: nil, beats: nil)
      period = Motion.period(:orbit, every, beats, 4, "orbit(radius: 40, every: 4)", "orbit(radius: 40, beats: 8)")
      if radius.nil?
        box = Motion.extent(self)
        radius = box ? [box.width, box.height].max : 20.0
      end
      Check.number(radius, word: :orbit, name: :radius, example: "orbit(radius: 40, every: 4)", min: 0)
      Motion.word(self, period) do |art, p|
        x, y = Geometry.polar(radius, 360.0 * p)
        Asobi.transform(art, Affine.translate(x, y))
      end
    end

    # Fade to +to+ (0 is invisible, 1 is solid) and back.
    # With +from:+, fades from +from+ to +to+ (1 if left out) and back,
    # replacing any opacity the picture already had. Without +from:+,
    # multiplies the picture's own opacity from 1 to +to+ (0.2 if left out).
    def fade(every_ = nil, every: nil, beats: nil, from: nil, to: nil)
      period = Motion.period(:fade, every.nil? ? every_ : every, beats, 2, "fade(every: 2, to: 0.2)", "fade(beats: 4)")
      if from.nil?
        target = to.nil? ? 0.2 : Check.number(to, word: :fade, name: :to, example: "fade(every: 2, to: 0.2)", min: 0, max: 1)
        Motion.word(self, period, farthest: 0.5) do |art, p|
          amount = (1 - (1 - target) * Asobi.swell(p)).round(9) # so fade(to: 0.2) reaches exactly 0.2
          next art if amount == 1

          Asobi.restyle(art) { |s| s.merge(opacity: (s[:opacity] || 1.0) * amount) }
        end
      else
        example = "fade(from: 0, to: 1, every: 2)"
        start = Check.number(from, word: :fade, name: :from, example:, min: 0, max: 1)
        target = to.nil? ? 1.0 : Check.number(to, word: :fade, name: :to, example:, min: 0, max: 1)
        Motion.word(self, period, farthest: 0.5) do |art, p|
          amount = (start + (target - start) * Asobi.swell(p)).round(9)
          Asobi.restyle(art) { |s| s.merge(opacity: amount) }
        end
      end
    end

    # Stay at +from+ (0, invisible, by default) at rest, jump to +to+ (1)
    # when it starts, and fade back down to +from+. Built for beats, clicks
    # and keys (on_beat, when_clicked), and blinks on the clock too.
    #   dot.flash.on_beat(:music)
    #   ring.flash(from: 0.15, every: 0.4).on_beat(:music)
    def flash(every_ = nil, every: nil, beats: nil, from: 0, to: 1)
      period = Motion.period(:flash, every.nil? ? every_ : every, beats, 0.5, "flash(every: 0.5)", "flash(beats: 1)")
      example = "flash(every: 0.5, from: 0, to: 1)"
      start = Check.number(from, word: :flash, name: :from, example:, min: 0, max: 1)
      target = Check.number(to, word: :flash, name: :to, example:, min: 0, max: 1)
      Motion.word(self, period, flash: true) do |art, p|
        amount = (p.zero? ? start : start + (target - start) * (1 - p)**2).round(9)
        Asobi.restyle(art) { |s| s.merge(opacity: amount) }
      end
    end

    # Jump +height+ up and fall back, like a ball: slow at the top, fast
    # near the ground.
    def bounce(height_ = nil, height: height_ || 20, every: nil, beats: nil)
      period = Motion.period(:bounce, every, beats, 1, "bounce(height: 20, every: 1)", "bounce(height: 20, beats: 2)")
      Check.number(height, word: :bounce, name: :height, example: "bounce(height: 20, every: 1)")
      Motion.word(self, period, farthest: 0.5) do |art, p|
        Asobi.transform(art, Affine.translate(0, -height * 4 * p * (1 - p)))
      end
    end

    # Go there and come back, smoothly. With nothing given, to the right by
    # the picture's width.
    def drift(right_ = nil, right: right_, left: nil, up: nil, down: nil, every: nil, beats: nil)
      period = Motion.period(:drift, every, beats, 4, "drift(right: 40, every: 4)", "drift(right: 40, beats: 8)")
      if [right, left, up, down].all?(&:nil?)
        box = Motion.extent(self)
        right = box ? box.width : 0
      end
      amounts = { right:, left:, up:, down: }.transform_values { _1 || 0 }
      amounts.each { |name, v| Check.number(v, word: :drift, name:, example: "drift(right: 40, every: 4)") }
      dx = amounts[:right] - amounts[:left]
      dy = amounts[:down] - amounts[:up]
      Motion.word(self, period, farthest: 0.5) do |art, p|
        s = Asobi.swell(p)
        Asobi.transform(art, Affine.translate(dx * s, dy * s))
      end
    end

    # Change colour from +from+ (black if not given) to +to+ and back.
    #   shift_color(:gold)           black, gold, black ...
    #   shift_color(:navy, :gold)    navy, gold, navy ...
    # With all: true the colour wins inside a group too, as colored(all: true).
    def shift_color(first = nil, second = nil, from: nil, to: nil, every: nil, beats: nil, all: false)
      if second.nil?
        to ||= first
      else
        from ||= first
        to ||= second
      end
      from ||= :black
      to ||= :crimson
      period = Motion.period(:shift_color, every, beats, 4, "shift_color(to: :crimson, every: 4)",
                             "shift_color(:navy, :gold, beats: 8)")
      Color.css(from)
      Color.css(to)
      all = Asobi.all_option(all, word: :shift_color, example: "row.shift_color(:navy, :gold, all: true)")
      source = Motion.reach(self)
      if all && !source.is_a?(Motion)
        # On a still picture the colours inside are cleared once, here, not
        # at every frame. When nothing inside follows the colour after that
        # (no lines: clearing again changes nothing), each frame only paints
        # the outside, as without all:.
        source = Asobi.clear_paint(source, nil)
        all = !Asobi.clear_paint(source, "black").equal?(source)
      end
      Motion.word(source, period, farthest: 0.5) { |art, p| Asobi.paint(art, [Color.mix(from, to, Asobi.swell(p))], all:) }
    end

    # Your own motion. The block gets the picture and t, which runs from
    # 0.0 up to 1.0 every +seconds+ seconds (or every +beats+ beats), and
    # answers the picture then.
    #   star.animate(4) { |picture, t| picture.rotate(t * 360).scale(1 + t) }
    #   star.animate(beats: 2) { |picture, t| picture.scale(1 + t) }
    def animate(seconds = nil, every: nil, beats: nil, &block)
      unless block
        raise Messages.error(ArgumentError, :need_block, word: :animate,
                                                         example: "animate(4) { |picture, t| picture.rotate(t * 360) }")
      end

      period = Motion.period(:animate, every.nil? ? seconds : every, beats, 4,
                             "animate(4) { |picture, t| picture.rotate(t * 360) }",
                             "animate(beats: 8) { |picture, t| picture.rotate(t * 360) }")
      Motion.word(self, period) { |art, t| block.call(art, t) }
    end

    # Only a picture in motion can be staggered: see Motion#one_by_one.
    def one_by_one(*, **)
      raise Messages.error(ArgumentError, :no_motion_word)
    end
  end

  class << self
    # 0 at the start of a loop, 1 halfway, 0 again at the end; smooth.
    def swell(phase) = (1 - Math.cos(2 * Math::PI * phase)) / 2

    # art.rb's versions are replaced (not wrapped) by the ones below.
    remove_method :art, :pair, :gather, :change

    # Pictures only. A Motion is a picture in motion, and is refused with a
    # hint to take one moment of it; things that become motions (a list
    # holding one, an object whose to_art answers one) answer that Motion.
    def art(object, as: nil)
      raise Motion.not_a_picture(object) if object.is_a?(Motion)

      Motion.reach(object, as:)
    end

    # The doors of art.rb, widened: when a picture meets a motion, the
    # answer is a motion that does the same at every moment.
    def pair(a, b, &block)
      Motion.combine([Motion.reach(a), Motion.reach(b)]) { |(x, y)| block.call(x, y) }
    end

    def gather(things, as: nil, &block)
      items = things.to_a
      return Motion.combine([as]) { |(shape)| gather(items, as: shape, &block) } if as.is_a?(Motion)

      Motion.combine(items.map { Motion.reach(_1, as:) }, &block)
    end

    def change(thing, &block)
      Motion.combine([Motion.reach(thing)]) { |(art)| block.call(art) }
    end
  end

  Messages.add(:motion_not_picture,
               en: "%{thing} is a picture in motion, not one still picture. Take the picture at one moment with at, like motion.at(0)",
               ja: "%{thing} は動いている絵で、止まった1枚の絵ではありません。ある時刻の絵は at で取り出せます。例：motion.at(0)")
  Messages.add(:need_positive,
               en: "%{word} needs %{name} to be more than 0 seconds, like %{example}. You gave %{got}.",
               ja: "%{word} の %{name} には 0 より大きい秒数を渡してください（いまは %{got}）。例：%{example}")
  Messages.add(:no_motion_word,
               en: "one_by_one staggers a motion word, so write it right after one (spin, pulse, sway ...), like dot.repeat(12).in_ring.pulse(every: 1).one_by_one",
               ja: "one_by_one は動きの言葉（spin、pulse、sway など）の直後に書いてください。例：dot.repeat(12).in_ring.pulse(every: 1).one_by_one")
  Messages.add(:no_reel,
               en: "saving a motion needs Asobi::Reel, which is not loaded. Use require \"asobi\", or save one moment: motion.at(0).save(\"still.svg\"). You gave %{path}.",
               ja: "動きを保存するには Asobi::Reel が必要ですが、読み込まれていません。require \"asobi\" を使うか、ある時刻の絵を保存してください（いまは %{path}）。例：motion.at(0).save(\"still.svg\")")
  Messages.add(:bad_motion_save,
               en: "Use motion.save(\"flower.html\") to save the animation or motion.at(0).save(\"still.svg\") to save one frame. You gave %{path}.",
               ja: "アニメーションの保存先には .html を指定してください（いまは %{path}）。例：motion.save(\"flower.html\")。静止画は motion.at(0).save(\"still.svg\") で保存できます。")
end
