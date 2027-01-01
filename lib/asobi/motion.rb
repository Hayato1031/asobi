# frozen_string_literal: true

require_relative "room"
require_relative "ease"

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

    # How a motion was made (DESIGN.md section 16, "Ruby での持ち方"):
    # besides the closed function at(t), which stays exactly 0.3's, every
    # Motion keeps its plan, from which a canvas build makes its clock
    # parts (Asobi::Clock). Motion#plan answers one of these:
    module Plan
      # A motion word on +source+ (a picture, or a Motion).
      #   is        :spin :pulse :sway :orbit :fade :flash :bounce :drift :shift_color
      #   every     its own loop in seconds (Float; beats already seconds)
      #   beats     the Beats its loop was written in, or nil (seconds): the
      #             whole word is in beats then, one_by_one's gap too
      #   params    its numbers (Symbol keys): clockwise (false only), to, by,
      #             radius, from, height, dx, dy; shift_color from/to (CSS
      #             colours), more (the third colour on, when there are)
      #             and all; ease (a name of Asobi::Ease, only when it is not
      #             the word's own way). pulse: to is the factor across,
      #             height the one down (only when they differ), from the
      #             point it grows from (Anchor.check's, only when not the
      #             origin, for one_by_one) and point where that is on the
      #             picture's box or room, [x, y] (only when not 0, 0)
      #   farthest  the phase where it is farthest out (0.5; sway 0.25, or
      #             (1 - x*) / 2 with an ease; shift_color of n colours
      #             (n - 1) / n), or nil
      #   stagger   nil, or one_by_one's gap: :even or seconds
      #   step      ->(source_picture, t, own) { picture }: the word at page
      #             time t with its own clock at +own+ (Ruby's formula)
      #   effect    ->(picture, phase, alone) { picture }: the word on one
      #             picture at one point of its loop (+alone+: one picture
      #             of a one_by_one group, moved to the origin)
      Word = Data.define(:is, :every, :params, :farthest, :source, :stagger, :step, :effect, :beats) do
        def initialize(is:, every:, params:, farthest:, source:, stagger:, step:, effect:, beats: nil) = super
      end

      # A block that draws every moment:
      #   kind :animate  block(picture, t) over +every+ (t from 0.0 to 1.0);
      #                  +source+ is the picture or Motion it gets
      #   kind :motion   Asobi.motion's block(seconds); no source
      #   step, stagger, effect, beats  as for Word (for :motion, step is
      #                  ->(seconds) { ... } and effect is nil)
      Frames = Data.define(:kind, :every, :source, :stagger, :step, :effect, :beats) do
        def initialize(kind:, every:, source:, stagger:, step:, effect:, beats: nil) = super
      end

      # Pictures put together (a picture word, an arranging word, +, to_art
      # ...): +block+ gets the parts' pictures (Rooms for the moving ones)
      # and answers the picture.
      Combine = Data.define(:parts, :block)

      # The block of a Combine made by on, under and +. dots.reduce(:+) of
      # moving pictures is one Combine with every dot in its parts, not a
      # Combine in a Combine for each (Motion.stack), so asking for a moment
      # does not go deeper with every + (see Many#deep?). Its answer is
      # nested as it was written: +order+ says when to take the next part
      # (:part) and when to put the last two together (:on or :under).
      Pile = Data.define(:order) do
        def call(pictures)
          made = []
          taken = -1
          order.each do |step|
            next made << pictures[taken += 1] if step == :part

            b = made.pop
            a = made.pop
            made << Many.new(step == :on ? [b, a] : [a, b])
          end
          made.last
        end

        def to_proc = method(:call).to_proc
      end

      # trail: +count+ earlier copies of +source+, +gap+ seconds apart
      # (+tidy+: the times rounded to a billionth, as 0.3).
      Trail = Data.define(:source, :count, :gap, :tidy)

      # A reaction word that leaves parts on the page clock (D1, the Motion
      # case: flower.spin.pulse.when_clicked). +targets+ are the motions it
      # moves (Motion.targets); the rest of +source+ keeps the page clock.
      # The other fields are those of Asobi::Reaction (slider, toggle and
      # beat too: flower.spin.pulse.when_pressed("1", toggle: true); band
      # and bands: flower.spin.pulse.by(by(:music, bands: 8)[3]); osc, lo,
      # hi and hit: flower.spin.pulse.on_osc("/kick"); midi:
      # flower.spin.pulse.on_midi(note: 36); sent:
      # flower.spin.pulse.when_clicked.sending("/note", 60); and once:
      # flower.spin.pulse.when_hovered).
      React = Data.define(:source, :targets, :turn, :key, :from, :what, :sound, :slider, :toggle, :beat, :band, :bands,
                          :osc, :midi, :lo, :hi, :hit, :sent, :once, :curve)
    end

    # The plan of this motion (a Plan::...). Internal: for a canvas build.
    attr_reader :plan

    # The seed seedless randomness draws from inside it. Internal.
    attr_reader :seed

    # Combined loops longer than this give way to their longest part.
    LONGEST = 60
    # How close two periods may be and still count as the same (seconds).
    TOLERANCE = Rational(1, 10_000)

    # A stand-in whose box is a given Box (a room), for Anchor.point.
    Spot = Data.define(:room) do
      def box(_m) = room
    end

    # Asobi::Motion.new(2) { |seconds| picture }
    def initialize(every = 1.0, &block)
      unless block
        raise Messages.error(ArgumentError, :need_block, word: :motion,
                                                         example: "Asobi.motion(2) { |seconds| circle.rotate(seconds * 180) }")
      end

      loop = Motion.length(every, :motion, :every, "Asobi.motion(2) { |seconds| ... }")
      seconds = loop.to_f
      setup(seconds, block, nil, Plan::Frames.new(kind: :motion, every: seconds, source: nil, stagger: nil, step: block,
                                                  effect: nil, beats: (loop if loop.is_a?(Beats))))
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
    # Only the motion words a reaction would move count (D1: the nearest
    # word, through picture words, trail and one_by_one; see
    # Motion.targets): flower.spin.pulse is out and back (the pulse), and
    # so is flower.pulse.colored(:red). Several of them (a combined
    # picture) keep it only when they all have the same loop and the same
    # farthest moment; otherwise it is nil (see Motion.shared_peak).
    def peak
      return @peak if defined?(@peak)

      @peak = Motion.shared_peak(Motion.targets(self).map { _1.send(:own_peak) })
    end

    # True when a reaction word would move a flash (flash jumps bright the
    # moment it starts, so it cannot follow a value: see Motion#by).
    # dot.flash.spin is false: by moves the spin. Internal.
    def flashes = Motion.targets(self).any? { _1.plan.is_a?(Plan::Word) && _1.plan.is == :flash }

    # The picture at +seconds+ (any number; it repeats every +every+ seconds).
    def at(seconds = 0)
      Check.number(seconds, word: :at, name: :seconds, example: "motion.at(0.5)", of: :time)
      made = Room.made
      found = Motion.quietly(@seed) { Motion.node_at(@function.call(seconds.to_f), seconds.to_f) }
      Room.made == made ? found : Room.resolve(found)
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

    # The room the motion needs over one loop (D11): see Motion#room.
    def bounds = room || Box.new(0.0, 0.0, 0.0, 0.0)

    # The room the motion takes (a Box, nil when it draws nothing): where
    # it can be at any moment of its loop, worked out from the words' own
    # formulas (DESIGN.md section 16, "場所の出し方"), so nothing between
    # two frames is missed. +range+ :peak is the room of a value's way out
    # only (a reaction by value: the words it moves from the start to
    # their farthest point). Worked out once.
    def room(range = nil)
      found = measured(range)
      found.is_a?(Clock::Pending) ? @rooms[range] = Memo.during { told(found, range) } : found
    rescue Clock::Unkept # its frames another way (measured_by) will not do
      @rooms.delete(range)
      raise if Clock.again? # nor what a room around it was about to be measured from
      retry
    end

    # room(+range+) when it is known, or what will know it: a room measured
    # from the pictures of the motion's frames is their Clock::Film until
    # those are made, or someone asks for the room (a canvas build makes
    # those pictures anyway). Internal.
    def measured(range = nil)
      @rooms ||= {}
      found = @rooms[range]
      return @rooms[range] = told(found, range) if found.is_a?(Clock::Pending) && found.done?
      return found if @rooms.key?(range)

      found = Memo.during { Motion.room_of(self, range) }
      return found if found.is_a?(Clock::Pending) && !found.motion.equal?(self) # (a trail's source has it)

      @rooms[range] = found
    end

    # Is room(+range+) worked out already? Internal.
    def room_known?(range = nil) = !@rooms.nil? && @rooms.key?(range) && !measured(range).is_a?(Clock::Pending)

    # How many times thicker a line gets in the frames the room is measured
    # from (all of them: the room is). Internal.
    def frames_times(range)
      room(range)
      (@times && @times[range]) || (film.done? ? film.times : 1.0)
    end

    # The room is measured by +film+ from now on, which makes the motion's
    # frames another way (Clock::Builder#live_frames); nil: as it was at
    # first. Not when the room is known. Internal.
    def measured_by(film)
      return if room_known?

      film ? (@rooms ||= {})[nil] = film : @rooms&.delete(nil)
    end

    # What was worked out about the room goes: it may come from frames that
    # could not be kept after all (Clock::Builder#tree). Internal.
    def forget_room
      @rooms = @room_reaches = @scale_bounds = @times = nil
      %i[@item_rooms @item_reaches].each { remove_instance_variable(_1) if instance_variable_defined?(_1) }
    end

    # The pictures of the motion over +every+ seconds, each made once
    # (Clock::MotionFilm): those its room is measured from, when they are
    # the same ones. The film of those stays with the motion: what a
    # preview made is still there for the reel after it. Internal.
    def film(every = nil)
      return @film ||= Clock::MotionFilm.new(self) unless every

      measured
      @film&.shows?(every) ? @film : Clock::MotionFilm.new(self, only: every)
    end

    # Did a picture made for the room look inside a moving part
    # (Room.baked!)? Internal.
    def looked? = !@film.nil? && @film.looked?

    # How far what the motion draws gets from the centre of room(+range+)
    # at any moment of its loop (nil when it draws nothing): never less
    # than it really gets, and for round things exactly that (a wheel that
    # changes colour reaches its petals' tips, not its room's corners).
    # Worked out from the words' own formulas, as the room is (see
    # Motion.reach_of), and only when a turn meets the room. Internal.
    def room_reach(range = nil)
      @room_reaches ||= {}
      return @room_reaches[range] if @room_reaches.key?(range)

      @room_reaches[range] = Memo.during { Motion.reach_of(self, range) }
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
        args = args.map { Motion.own(_1) } # (asked again at every moment)
        options = options.transform_values { Motion.own(_1) }
        stay = %i[in_fan change_each].include?(word)
        changed = Motion.combine([by_room(nested: stay)]) do |(node)|
          Many.of(node, !stay).public_send(word, *args, **options, &block)
        end
        changed.at(0) # say what is wrong now, not when playing
        changed
      end
    end

    # --- picking, while it moves (DESIGN.md section 16) ----------------------
    # The picking words of Asobi::Many, on a picture in motion. They go
    # through the motion words to the pictures inside and pick some of
    # them; the motion goes on as it was, each part on its own clock. The
    # answer is as Many's: the pictures stay where they were, in their
    # order (section 6).
    #
    #   ring = star.repeat(12).in_ring.spin(every: 8)
    #   ring.take(6)                                 half of the ring, turning
    #   ring[0..5], ring.first(6), ring.drop(6), ring.last(2)
    #   ring.select.with_index { |_, i| i.even? }
    #
    # Some pictures are a Motion (also none). One picture (ring[0], first,
    # last) is that picture's Motion, or nil when there is none at 0
    # seconds. The block of select, filter and reject is asked once, as the
    # word is written, about each picture at 0 seconds (ring.at(0)), and the
    # pictures it picks stay picked: the same numbers at every moment, in
    # every renderer. Frames (animate) are picked by number in every frame;
    # a frame without that picture draws none of it.
    #
    # A reaction word (D1) and trail go through too, and are put back as
    # they were on what is picked:
    #   ring.pulse.when_clicked.take(3)   is ring.pulse.take(3).when_clicked
    #   ring.spin.trail.take(3)           is ring.spin.take(3).trail

    def [](*where) = picking(:[], where)
    alias_method :slice, :[]

    def first(*count) = picking(:first, count)
    def last(*count) = picking(:last, count)
    def take(count) = picking(:take, [count])
    def drop(count) = picking(:drop, [count])

    # Without a block, an Enumerator whose answer is still a Motion:
    #   ring.select.with_index { |_, i| i.even? }
    def select(&block) = block ? picking(:select, [], &block) : enum_for(:select)
    def filter(&block) = block ? picking(:filter, [], &block) : enum_for(:filter)
    def reject(&block) = block ? picking(:reject, [], &block) : enum_for(:reject)

    # The picking +word+ with +args+ (a block for select, filter, reject):
    # through a reaction or a trail to what it is on, picked there and the
    # same reaction or trail put back; anything else by Motion.combine,
    # which hands the block each moving part as a Room (Room#many splits a
    # part that moves the pictures of a group alike into one Room each, so
    # what is picked keeps its clock part).
    def picking(word, args, &block)
      case (plan = @plan)
      when Plan::React
        picked = plan.source.public_send(word, *args, &block)
        picked && Motion.react(picked, **plan.to_h.except(:source, :targets))
      when Plan::Trail
        picked = plan.source.public_send(word, *args, &block)
        picked = picked&.trail(count: plan.count, gap: plan.tidy ? nil : plan.gap)
        picked && sent ? picked.carrying(sent) : picked
      else
        given = by_room(nested: true)
        now = Many.of(given.at(0)) # the pictures at 0 seconds
        return by_numbers(picked_numbers(now, word, &block)) if block
        return nil if now.public_send(word, *args).nil? # (a wrong count says so here, now)

        kept = moved_look
        Motion.combine([given]) do |(node)|
          group = Many.of(node)
          picked = group.public_send(word, *args)
          look = group.style.slice(*kept)
          # (some pictures are a group with its look already)
          next picked if look.empty? || group.items.none? { _1.equal?(picked) }

          Many.made([picked].freeze, look.freeze)
        end
      end
    end

    # The parts of a group's look that the motion words on it move: the
    # colour of shift_color (a line's with its width), how solid fade and
    # flash make it. They are on the group, and one picture picked from it
    # leaves the group and its still look behind, as a Many's does
    # (dots.colored(:red).first), but not what moves:
    # dots.shift_color(:red, :blue).first changes colour as the dots do.
    # Internal.
    def moved_look
      case (plan = @plan)
      when Plan::Word
        inside = plan.source.is_a?(Motion) ? plan.source.moved_look : []
        plan.stagger ? inside : inside | MOVED_LOOK.fetch(plan.is, [])
      when Plan::Frames then plan.source.is_a?(Motion) ? plan.source.moved_look : []
      when Plan::Combine then plan.parts.one? ? plan.parts.first.moved_look : [] # (one part: a Motion)
      else []
      end
    end
    MOVED_LOOK = { shift_color: %i[fill stroke stroke_width], fade: %i[opacity], flash: %i[opacity] }.freeze

    # The numbers of the pictures of +group+ that the block of select or
    # filter keeps, or that the block of reject does not (asked once each,
    # in order, as Many#select asks: with_index counts along).
    def picked_numbers(group, word, &block)
      group.each_with_index.filter_map do |picture, i|
        kept = block.call(picture)
        i if word == :reject ? !kept : kept
      end
    end

    # The pictures +numbers+ of the group at every moment, each where it
    # stands, with the group's style (as Many's picking keeps it).
    def by_numbers(numbers)
      Motion.combine([by_room(nested: true)]) do |(node)|
        group = Many.of(node)
        Many.new(numbers.filter_map { group.items[_1] }, group.style)
      end
    end
    private :picking, :picked_numbers, :by_numbers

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
      Check.number(gap, word: :one_by_one, name: :gap, example: "one_by_one(gap: 0.1)", min: 0, of: :time) unless gap.nil?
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
      n = Check.whole(count, word: :trail, name: :count, example: "trail(count: 5, gap: 0.1)", min: 1, max: Check::MOST_PARTS)
      tidy = gap.nil?
      Check.number(gap, word: :trail, name: :gap, example: "trail(count: 5, gap: 0.1)", min: 0, of: :time) unless tidy
      gap = tidy ? TRAIL_GAP : gap.to_f
      source = self
      stagger = @stagger && ->(g) { source.stagger_by(g).trail(count: n, gap: tidy ? nil : gap) }
      # (no peak of its own: a reaction by value goes through it, see peak)
      moment = ->(seconds) { Memo.at(source, tidy ? seconds.round(9) : seconds) }
      plan = Plan::Trail.new(source:, count: n, gap:, tidy:)
      Motion.build(every, stagger:, plan:) do |t|
        Motion.trail_layers(n, gap, t, moment)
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
      # +plan+ is how it is made (see Plan). +seed+, when given, is the
      # seed it draws from (a motion asobi makes from another one draws as
      # that one did, and takes nothing from the run's random sequence).
      def build(every, stagger: nil, plan: nil, seed: nil, &function)
        allocate.tap { _1.send(:setup, every.to_f, function, stagger, plan, seed) }
      end

      # The trail's picture at +t+ (see Motion#trail): +moment+ gives the
      # picture at a time.
      def trail_layers(n, gap, t, moment)
        layers = n.downto(1).map do |k|
          fade = trail_fade(n, k)
          Asobi.restyle(moment.call(t - k * gap)) { |s| s.merge(opacity: ((s[:opacity] || 1.0) * fade).round(6)) }
        end
        Many.new(layers + [moment.call(t)])
      end

      # How solid the copy +k+ moments back is, of +n+ (0.3's formula).
      def trail_fade(n, k) = (TRAIL_FIRST - (TRAIL_FIRST - TRAIL_FAINTEST) * (k - 1) / [n - 1, 1].max).round(6)

      # What a word was given, for the motion to keep: a String or an Array
      # (over: [300, 100]) as it is now, whatever is done to it later. The
      # one that was given is not frozen.
      def own(given)
        case given
        when String then given.dup.freeze
        when Array then given.map { own(_1) }.freeze
        else given
        end
      end

      # Like Asobi.art, but a Motion (or anything that becomes one) is
      # answered as it is instead of being refused.
      def reach(object, as: nil)
        return object if object.is_a?(Motion)
        return combine([as]) { |(shape)| reach(object, as: shape) } if as.is_a?(Motion)
        return object if object.is_a?(Node)

        Convert.follow(object, as) { _1.is_a?(Node) || _1.is_a?(Motion) }
      end

      # The picture +thing+ shows at +seconds+.
      def node_at(thing, seconds)
        return thing if thing.is_a?(Node)

        found = reach(thing)
        return found unless found.is_a?(Motion)

        Sending.none!(found) # (a motion a block answers is only its picture then)
        found.at(seconds)
      end

      # Several parts (pictures or motions) made into one with +block+,
      # which gets the parts' pictures at each moment: a Room for each
      # moving part (Asobi::Room), so the block places them by their rooms
      # and the arrangement never changes while they play (D11). A motion
      # if any part is one.
      #
      # +plan+: the same as a plan with more to it (see stack).
      def combine(parts, plan: nil, &block)
        return block.call(parts) unless parts.any?(Motion)

        motions = parts.grep(Motion).uniq(&:__id__)
        staggerable = motions.select(&:staggerable?)
        stagger =
          if staggerable.size == 1
            chosen = staggerable.first
            lambda do |gap|
              staggered = chosen.stagger_by(gap)
              combine(parts.map { _1.equal?(chosen) ? staggered : _1 }, &block)
            end
          end
        plan ||= Plan::Combine.new(parts: parts.dup.freeze, block:)
        build(lcm_period(motions.map(&:every)), stagger:, plan:) do |t|
          plan.block.call(plan.parts.map { _1.is_a?(Motion) ? _1.roomy(t) : _1 })
        end
      end

      # +a+ :on or :under +b+ (pictures or motions). The parts of one that
      # was itself put together this way become parts of the answer
      # (Plan::Pile).
      def stack(a, b, way)
        parts = []
        order = []
        [a, b].each do |thing|
          inner = thing.plan if thing.is_a?(Motion) && !thing.sent # (what it sends stays with it)
          if inner.is_a?(Plan::Combine) && inner.block.is_a?(Plan::Pile)
            parts.concat(inner.parts)
            order.concat(inner.block.order)
          else
            parts << thing
            order << :part
          end
        end
        plan = Plan::Combine.new(parts: parts.freeze, block: Plan::Pile.new(order: (order << way).freeze))
        combine([a, b], plan:, &Plan::Pile.new(order: [:part, :part, way]))
      end

      # A motion word: +effect+ gets a picture and the phase (0.0 up to 1.0)
      # and answers that picture at that point of the loop; a third
      # argument, true, says the picture is one of a one_by_one group, on
      # its own at the origin. +farthest+ is the phase where the word is
      # farthest out, for a word that goes out and comes back (pulse: 0.5),
      # or nil for one that goes one way round. +is+ and +params+ name the
      # word and its numbers for the plan; without +is+ it is your own block
      # (animate), which gets a moving picture as a Room (a hole:
      # Asobi::Room). +period+ is its loop: seconds, or Beats (Motion.period).
      def word(receiver, period, farthest: nil, is: nil, params: {}, &effect)
        source = reach(receiver)
        beats = period if period.is_a?(Beats)
        period = period.to_f
        every = source.is_a?(Motion) ? lcm_period([source.every, period]) : period
        live = is.nil? && source.is_a?(Motion)
        make = lambda do |gap|
          source = source.by_room if gap && source.is_a?(Motion)
          # (a group whose places follow a value is one part, but one_by_one wants its pictures)
          given = (Value.many(source) if gap) || source
          step = lambda do |node, t, own|
            node = Value.many(node) || node if gap
            if gap && node.is_a?(Many) && node.size > 1
              unit = gap == :even ? period / node.size : gap
              items = node.items.each_with_index.map do |item, i|
                on_its_own(item, t, pivot(params)) { |alone| effect.call(alone, phase(own - i * unit, period), true) }
              end
              Many.new(items, node.style)
            else
              node_at(effect.call(node, phase(own, period)), t)
            end
          end
          plan =
            if is
              Plan::Word.new(is:, every: period, params: params.freeze, farthest:, source: given, stagger: gap, step:,
                             effect:, beats:)
            else
              Plan::Frames.new(kind: :animate, every: period, source: given, stagger: gap, step:, effect:, beats:)
            end
          build(every, stagger: gap ? nil : make, plan:) do |t|
            node = given.is_a?(Motion) ? given.at(t) : given
            node = Room.make(source, node) if live
            step.call(node, t, t)
          end
        end
        make.call(nil)
      end

      # +item+ moved so the centre of its box is at the origin, changed by
      # the block, then moved back: the change happens around its own centre.
      # +home+: the point of a part that follows a value that is at the
      # origin instead (pivot).
      def on_its_own(item, t, home = :center)
        box = item.box(IDENTITY)
        return node_at(yield(item), t) unless box

        homed, back = Value.alone(item, home)
        return back.call(node_at(yield(homed), t)) if back

        x = box.cx
        y = box.cy
        alone = Asobi.transform(item, Affine.translate(-x, -y))
        Asobi.transform(node_at(yield(alone), t), Affine.translate(x, y))
      end

      # The pulse (a Motion) that moves the group in +node+, a picture with Rooms,
      # around a point that follows a value (Art#pulse), or nil.
      def pulse_at_value(node)
        case node
        when Transformed, Styled then pulse_at_value(node.art)
        when ValuePart
          base = node.motion.base
          return pulse_at_value(base) unless node.motion.step.is_a?(ValuePart::Follow) && base.is_a?(Room)

          base.part if node.group?
        when Room
          source, = node.part.made_of if node.part.is_a?(Motion)
          pulse_at_value(source.roomy(0.0)) if source.is_a?(Motion) && source.held?
        end
      end

      # The word or the trail that made +plan+, on another +source+.
      def again(plan, source)
        return source.trail(count: plan.count, gap: plan.tidy ? nil : plan.gap) if plan.is_a?(Plan::Trail)

        words = plan.is_a?(Plan::Word) ? { farthest: plan.farthest, is: plan.is, params: plan.params } : {}
        made = word(source, plan.beats || plan.every, **words, &plan.effect)
        plan.stagger ? made.stagger_by(plan.stagger) : made
      end

      # The point of a picture that a word with +params+ goes around after
      # one_by_one, when that is a named one (pulse(from: :bottom)).
      def pivot(params) = params[:from].is_a?(Symbol) ? params[:from] : :center

      # The room of a pulse to +w+ times the width and +h+ times the height
      # from the +anchor+ of +art+, a part each of whose pictures has its own.
      def pulsed_room(art, anchor, w, h)
        boxes = Value.whole(art).motion.boxes.compact
        grown = ValuePart::Around.new(matrix: Affine.scale(w, h || w), anchor:)
        Box.union(boxes + boxes.map { grown.moved(_1, nil) })
      end

      # --- the words' formulas, shared with the clock parts (Clock.at) ----

      # A word's +params+ with its ease, when it has one (Ease.check).
      def eased(params, ease) = ease ? params.merge(ease:) : params

      # Where the checked +anchor+ (Anchor.check: :bottom, [x, y] ...) is on
      # the box the block answers (nil: an empty picture; asked only for
      # a name): [x, y], or nil at the origin.
      def anchor_point(anchor)
        return nil if anchor.nil? || anchor == :origin

        x, y = anchor.is_a?(Array) ? anchor : Anchor.point(Spot.new(yield), anchor)
        x.zero? && y.zero? ? nil : [x.to_f, y.to_f].freeze
      end

      # +params+ of a word on one picture of a one_by_one group, on its own
      # at the origin with the box +box+: a pulse grows from that picture's
      # own point (DESIGN: "one_by_one は1つずつの箱").
      def alone_params(params, box)
        return params unless params.key?(:from)

        point = anchor_point(params[:from]) { box }
        point ? params.merge(point:) : params.except(:point)
      end

      # A pulse's transform when it is +s+ of the way out (0 to 1): +w+
      # times as wide and +h+ times as high at the farthest, around +point+
      # ([x, y]; nil: the origin), as scale(width:, height:, from:) does.
      def pulse_matrix(w, h, s, point)
        m = h == w ? Affine.scale(1 + (w - 1) * s) : Affine.scale(1 + (w - 1) * s, 1 + (h - 1) * s)
        return m unless point

        x, y = point
        Affine.translate(x, y) * m * Affine.translate(-x, -y)
      end

      # shift_color's colour at +p+ of its loop: two colours there and back
      # (0.3's swell, or the ease both ways), three or more round in turn,
      # the loop shared out evenly, each to the next with the ease
      # (:smooth when none), the last back to the first. CSS colours.
      def shift_mix(colors, p, ease)
        return Color.mix(colors[0], colors[1], Ease.there_and_back(ease, p)) if colors.size == 2

        n = colors.size
        k = (n * p).floor
        Color.mix(colors[k % n], colors[(k + 1) % n], Ease.at(ease || :smooth, n * p - k))
      end

      # --- rooms (DESIGN.md section 16, "場所の出し方") ------------------

      # The room of +motion+, or what will measure it (see Motion#measured).
      def room_of(motion, range)
        case (plan = motion.plan)
        when Plan::Word
          return staggered_room(motion) if plan.stagger

          upto = range == :peak && plan.farthest ? plan.farthest : 1.0
          word_room(plan.is, plan.params, source_room(plan.source), plan.source, upto)
        when Plan::Frames then range == :peak ? Clock::MotionFilm.new(motion, value: true) : motion.film
        when Plan::Combine then combine_room(motion, range)
        when Plan::Trail then plan.source.measured(range)
        when Plan::React then plan.source.measured(plan.turn == "value" ? :peak : nil)
        else motion.film
        end
      end

      def source_room(source) = source.is_a?(Motion) ? source.room : source.box(IDENTITY)

      # The room of the word +is+ (:spin ..., or its name as a String) with
      # +params+ on a source whose room is +b+, over the phases 0 to +upto+
      # (1.0: the whole loop). +source+ is the picture (nil: only its room
      # is known); +reach+: how far it reaches from the origin, and
      # +around+: how far from the centre of +b+, when known. No ease goes
      # outside 0 to 1 (Asobi::Ease), so an ease changes no room. Where its
      # letters may be (Box#words) moves as the room does.
      def word_room(is, params, b, source, upto = 1.0, reach: nil, around: nil)
        return nil unless b

        p = params
        case is.to_sym
        when :spin
          turned = ->(r) { Box.new(-r, -r, r, r) }
          turned.call(reach || far(source)).with_words(b.words && turned.call(far_of_box(b.words)))
        when :pulse then Box.union([b, b.alike { pulse_box(_1, p) }])
        when :sway then sway_room(p[:by], b, source, upto, reach, around)
        when :orbit then b.grow(p[:radius])
        when :bounce then Box.union([b, b.moved(0.0, -p[:height])])
        when :drift then Box.union([b, b.moved(p[:dx], p[:dy])])
        else b # fade, flash, shift_color
        end
      end

      # The box +b+ at a pulse's farthest (+p+: its params): to times as
      # wide and height times as high, around its point (each edge between
      # where it was and where it gets, all the way).
      def pulse_box(b, p)
        w = p[:to]
        return Box.new(b.x0 * w, b.y0 * w, b.x1 * w, b.y1 * w) unless p[:height] || p[:point]

        h = p[:height] || w
        x, y = p[:point] || [0.0, 0.0]
        Box.new(x + (b.x0 - x) * w, y + (b.y0 - y) * h, x + (b.x1 - x) * w, y + (b.y1 - y) * h)
      end

      # How far a picture or a moving part reaches from the origin.
      def far(source)
        return Room.reach(source) || 0.0 unless source.is_a?(Motion)

        far_of(source)
      end

      def far_of_box(b) = b ? [[b.x0, b.y0], [b.x1, b.y0], [b.x1, b.y1], [b.x0, b.y1]].map { Math.hypot(*_1) }.max : 0.0

      # How far a moving part reaches from the origin: its reach around the
      # centre of its room plus how far that centre is (for pictures put
      # together, each part's own: as their canvas build measures them),
      # and never past the room's farthest corner.
      def far_of(motion, range = nil)
        room = motion.room(range)
        return 0.0 unless room

        through =
          case (plan = motion.plan)
          when Plan::Combine
            found, baked = Room.watching_bakes { Room.reach(motion.roomy(0.0, range)) }
            baked ? nil : found
          when Plan::Trail then far_of(plan.source, range)
          when Plan::React then far_of(plan.source, plan.turn == "value" ? :peak : nil)
          else Math.hypot(room.cx, room.cy) + motion.room_reach(range)
          end
        [far_of_box(room), through].compact.min
      end

      # How far a moving part whose room is +b+ reaches from the origin, when
      # it reaches +r+ (or nil: not known) from the room's centre.
      def far_around(b, r) = r ? [far_of_box(b), Math.hypot(b.cx, b.cy) + r].min : far_of_box(b)

      # Turned every degree from -by to by (0 to by for a value's way out)
      # and at both ends, grown by what a turn of half a degree can add. A
      # moving part turns its room, and no farther than its reach (+around+,
      # from the room's centre).
      def sway_room(by, b, source, upto, reach, around = nil)
        lo, hi = upto < 1.0 ? [by, 0.0].minmax : [-by.abs, by.abs]
        angles = degrees(lo, hi)
        still = source && !source.is_a?(Motion)
        around ||= source.room_reach if source.is_a?(Motion)
        boxes = angles.map { |a| still ? source.box(Affine.rotate(a)) : Clock.room_box(b, Affine.rotate(a)) { around } }
        r = reach || (source ? far(source) : far_of_box(b))
        Box.union(boxes)&.grow(r * (1 - Math.cos(0.5 * Math::PI / 180)))
      end

      # The whole degrees of a swing from +lo+ to +hi+, and its two ends. One
      # that goes round and round comes by the same places again and again,
      # so of sway(by: 1e9) too one round is enough.
      def degrees(lo, hi) = (hi - lo > 720 ? 0..360 : lo.ceil..hi.floor).map(&:to_f) | [lo, hi]

      # --- reaches (Motion#room_reach) -----------------------------------

      # How far what +motion+ draws gets from the centre of its room.
      def reach_of(motion, range)
        room = motion.room(range)
        return nil unless room

        found =
          case (plan = motion.plan)
          when Plan::Word
            unless plan.stagger
              b = source_room(plan.source)
              r = b && (plan.source.is_a?(Motion) ? plan.source.room_reach : reach_about(plan.source, b))
              upto = range == :peak && plan.farthest ? plan.farthest : 1.0
              r && word_reach(plan.is, plan.params, b, r, room, upto)
            end
          when Plan::Combine
            found, baked = Room.watching_bakes { reach_about(motion.roomy(0.0, range), room) }
            baked ? nil : found
          when Plan::Trail then plan.source.room_reach(range)
          when Plan::React then plan.source.room_reach(plan.turn == "value" ? :peak : nil)
          end
        capped_reach(found, room)
      end

      # Motion#scale_bound.
      def scale_of(motion, range)
        case (plan = motion.plan)
        when Plan::Word
          source = plan.source
          inner = source.is_a?(Motion) ? source.scale_bound : Style.thickest(Asobi.art(source))
          return plan.is == :pulse ? inner * pulse_times(plan.params) : inner
        when Plan::Combine
          found, baked = Room.watching_bakes { Style.thickest(motion.roomy(0.0, range)) }
          return found unless baked
        when Plan::Trail then return plan.source.scale_bound(range)
        when Plan::React then return plan.source.scale_bound(plan.turn == "value" ? :peak : nil)
        end
        motion.frames_times(range)
      end

      # How many times bigger a pulse (+p+: its params) makes its picture.
      def pulse_times(p) = [1.0, p[:to], p[:height]].compact.max

      # How far +picture+ reaches from the centre of the box +b+.
      def reach_about(picture, b) = Room.reach(picture, Affine.translate(-b.cx, -b.cy))

      # A reach, never more than half the room's diagonal (the room holds
      # it all); that, when there is no formula (frames are any pictures).
      def capped_reach(found, room)
        corner = Math.hypot(room.width, room.height) / 2.0
        found ? [found, corner].min : corner
      end

      # How far the word +is+ with +params+ takes what it moves from the
      # centre of its +room+, when that reaches +r+ from the centre of its
      # own room +b+ (+upto+: as for word_room). Each word moves it as a
      # whole: spin turns it round the origin (its room is that circle's
      # box), pulse grows it (to its largest size), orbit, bounce and drift
      # carry it (as far as they go), sway turns it to and fro; the others
      # leave it where it is.
      def word_reach(is, params, b, r, room, upto = 1.0)
        p = params
        from = ->(x, y) { Math.hypot(x - room.cx, y - room.cy) }
        case is.to_sym
        when :spin then room.x1
        when :pulse then pulse_reach(p, b, r, from)
        when :sway then sway_reach(p[:by], b, r, room, upto)
        when :orbit then from.call(b.cx, b.cy) + r + p[:radius]
        when :bounce then [0.0, p[:height]].map { |h| from.call(b.cx, b.cy - h) }.max + r
        when :drift then [[0.0, 0.0], [p[:dx], p[:dy]]].map { |x, y| from.call(b.cx + x, b.cy + y) }.max + r
        else from.call(b.cx, b.cy) + r
        end
      end

      # pulse, at both ends: the centre grown around the point, and what
      # reaches +r+ from it grown by the larger factor. (+from+: how far a
      # point is from the centre of the word's room.)
      def pulse_reach(p, b, r, from)
        return [1.0, p[:to]].map { |k| from.call(b.cx * k, b.cy * k) + k.abs * r }.max unless p[:height] || p[:point]

        x, y = p[:point] || [0.0, 0.0]
        [[1.0, 1.0], [p[:to], p[:height] || p[:to]]].map do |w, h|
          from.call(x + (b.cx - x) * w, y + (b.cy - y) * h) + [w.abs, h.abs].max * r
        end.max
      end

      # sway: the centre turned at the angles of sway_room, plus what it
      # can move between two of them (half a degree of its circle).
      def sway_reach(by, b, r, room, upto)
        lo, hi = upto < 1.0 ? [by, 0.0].minmax : [-by.abs, by.abs]
        angles = degrees(lo, hi)
        farthest = angles.map do |a|
          x, y = Affine.rotate(a).apply(b.cx, b.cy)
          Math.hypot(x - room.cx, y - room.cy)
        end
        farthest.max + r + Math.hypot(b.cx, b.cy) * (0.5 * Math::PI / 180)
      end

      # one_by_one: each picture does the word around its own centre.
      def staggered_room(motion)
        rooms = staggered_rooms(motion)
        rooms ? dressed(Box.union(rooms), motion.plan) : motion.film
      end

      # +room+, of the pictures that do the word of +plan+ one by one, with the
      # line of their group around it (as wide as a pulse makes it) and what
      # its effects add.
      def dressed(room, plan)
        group = plan.source
        return room unless room && group.is_a?(Many) && group.size > 1

        if Style.stroked?(group.style)
          times = plan.is == :pulse ? pulse_times(plan.params) : 1.0
          room = room.grow(Style.stroke_width(group.style) / 2.0 * times * group.layers.map { Style.thickest(_1) }.max)
        end
        Effects.grow(room, group.style[:effects], IDENTITY)
      end

      # The room of each picture of a one_by_one, or nil when its source
      # moves or it is your own block (then the whole motion is sampled).
      def staggered_rooms(motion)
        plan = motion.plan
        source = plan.source
        return nil if source.is_a?(Motion) || !plan.is_a?(Plan::Word)
        return [word_room(plan.is, plan.params, source.box(IDENTITY), source)] unless source.is_a?(Many) && source.size > 1

        source.items.map do |item|
          box = item.box(IDENTITY)
          next nil unless box

          homed, back = Value.alone(item, pivot(plan.params))
          next pulsed_room(item, *plan.params.values_at(:from, :to, :height)) if back && pivot(plan.params) != :center
          if back
            r = (local = homed.box(IDENTITY)) && word_room(plan.is, alone_params(plan.params, local), local, homed)
            next r&.alike { back.call(Asobi.transform(Space.new(_1.width, _1.height), Affine.translate(_1.cx, _1.cy))).box(IDENTITY) }
          end

          home = Affine.translate(-box.cx, -box.cy)
          local = box.moved(-box.cx, -box.cy)
          moved = Asobi.transform(item, home)
          word_room(plan.is, alone_params(plan.params, local), local, moved)&.moved(box.cx, box.cy)
        end
      end

      # Pictures put together: the box of their picture with a Room for
      # each moving part, the same at every moment. A step that looked
      # inside a part (see Room#many) is sampled instead.
      def combine_room(motion, range)
        found, baked = Room.watching_bakes { motion.roomy(0.0, range).box(IDENTITY) }
        baked ? motion.film : found
      end

      # Motion#item_rooms.
      def item_rooms_of(motion)
        plan = motion.plan
        return nil unless plan.is_a?(Plan::Word)
        return staggered_rooms(motion) if plan.stagger

        source = Value.many(plan.source) || plan.source
        if source.is_a?(Motion)
          inner, reaches = items_of(source)
          inner&.each_with_index&.map do |b, i|
            r = reaches&.[](i)
            word_room(plan.is, plan.params, b, nil, 1.0, reach: b && far_around(b, r), around: r)
          end
        elsif source.is_a?(Many)
          source.items.map { word_room(plan.is, plan.params, _1.box(IDENTITY), _1) }
        end
      end

      # The rooms of the pictures of +source+, the moving source of a
      # motion word, and how far each reaches from the centre of its room
      # (nil: not known): its item_rooms and item_reaches, or for pictures
      # put together whose answer is a group (star.pulse.repeat(12).in_ring),
      # each picture's box with a Room for every moving part in it, the
      # same at every moment (D11). So a motion word over such a group
      # moves each of its pictures alike, and splits as it does over still
      # pictures. [nil, nil] when the pictures cannot be told apart (the
      # answer is not a group, or the block looked inside a part).
      def items_of(source)
        return [source.item_rooms, source.item_reaches] unless source.plan.is_a?(Plan::Combine)

        found, baked = Room.watching_bakes do
          picture = source.roomy(0.0)
          picture = Value.many(picture) || picture
          next unless picture.is_a?(Many)

          boxes = picture.items.map { _1.box(IDENTITY) }
          [boxes, picture.items.zip(boxes).map { |item, b| b && reach_about(item, b) }]
        end
        found && !baked ? found : [nil, nil]
      end

      # Motion#item_reaches: each picture's reach from the centre of its
      # item room, by the formulas of word_reach (one_by_one: around the
      # picture's own centre, as staggered_rooms).
      def item_reaches_of(motion)
        rooms = motion.item_rooms
        return nil unless rooms

        plan = motion.plan
        source = Value.many(plan.source) || plan.source
        found =
          if source.is_a?(Motion)
            inner_rooms, inner = items_of(source)
            inner_rooms.each_with_index.map do |b, i|
              b && rooms[i] && inner&.[](i) && word_reach(plan.is, plan.params, b, inner[i], rooms[i])
            end
          elsif plan.stagger && source.is_a?(Many) && source.size > 1
            source.items.each_with_index.map do |item, i|
              box = item.box(IDENTITY)
              next nil unless box && rooms[i] && !Value.alone(item, pivot(plan.params))

              home = ->(b) { b.moved(-box.cx, -box.cy) }
              word_reach(plan.is, alone_params(plan.params, home.call(box)), home.call(box), reach_about(item, box),
                         home.call(rooms[i]))
            end
          else
            items = source.is_a?(Many) && !plan.stagger ? source.items : [source]
            items.each_with_index.map do |item, i|
              b = item.box(IDENTITY)
              b && rooms[i] && word_reach(plan.is, plan.params, b, reach_about(item, b), rooms[i])
            end
          end
        rooms.each_with_index.map { |room, i| room && capped_reach(found[i], room) }
      end

      # --- reactions (D1, D12) -----------------------------------------------

      # The motions a reaction word on +motion+ moves: the nearest motion
      # word or frames, going through picture words, trail and one_by_one;
      # for pictures put together, one for each moving part. A part that
      # already reacts (Plan::React) has none.
      def targets(motion)
        case (plan = motion.plan)
        when Plan::Word, Plan::Frames then [motion]
        when Plan::Combine then plan.parts.grep(Motion).uniq(&:__id__).flat_map { targets(_1) }
        when Plan::Trail then targets(plan.source)
        else []
        end
      end

      # The first reaction (a Plan::React) in what +motion+ is made of, or nil.
      def reaction_in(motion)
        case (plan = motion.plan)
        when Plan::React then plan
        when Plan::Combine then plan.parts.grep(Motion).each { |part| found = reaction_in(part) and return found } && nil
        when Plan::Word, Plan::Frames, Plan::Trail then reaction_in(plan.source) if plan.source.is_a?(Motion)
        end
      end

      # Does anything of +motion+ still play on the page clock when the
      # motions in +moved+ follow a reaction?
      def page_clock?(motion, moved)
        case (plan = motion.plan)
        when Plan::Word, Plan::Frames then !moved.key?(motion) || plan.source.is_a?(Motion)
        when Plan::Combine then plan.parts.grep(Motion).any? { page_clock?(_1, moved) }
        when Plan::Trail then page_clock?(plan.source, moved)
        else true
        end
      end

      # The loops of what plays on the page clock.
      def page_loops(motion, moved)
        case (plan = motion.plan)
        when Plan::Word, Plan::Frames
          own = moved.key?(motion) ? [] : [plan.every]
          plan.source.is_a?(Motion) ? own + page_loops(plan.source, moved) : own
        when Plan::Combine then plan.parts.grep(Motion).uniq(&:__id__).flat_map { page_loops(_1, moved) }
        when Plan::Trail then page_loops(plan.source, moved)
        when Plan::React then page_loops(plan.source, plan.targets.to_h { [_1, true] }.compare_by_identity)
        else [motion.every]
        end
      end

      # A reaction word on +motion+ (when_clicked ...): a Reaction when
      # nothing is left on the page clock, else a Motion (D1).
      def react(motion, turn:, key: nil, from: nil, what: nil, sound: nil, slider: nil, toggle: nil, beat: nil, band: nil,
                bands: nil, osc: nil, midi: nil, lo: nil, hi: nil, hit: nil, sent: nil, once: nil, curve: nil)
        word = Reactions.word(turn, once)
        early = sent_by(motion) and raise sent_early(early, word)

        moved = targets(motion)
        if moved.empty?
          raise Messages.error(ArgumentError, :reaction_needs_motion, word:, example: Reactions::EXAMPLES.fetch(word))
        end

        moving = moved.to_h { [_1, true] }.compare_by_identity
        unless page_clock?(motion, moving)
          return Reaction.new(motion:, turn:, key:, from:, what:, sound:, slider:, toggle:, beat:, band:, bands:, osc:, midi:, lo:,
                              hi:, hit:, sent:, once:, curve:)
        end

        plan = Plan::React.new(source: motion, targets: moved.freeze, turn:, key:, from:, what:, sound:, slider:, toggle:, beat:,
                               band:, bands:, osc:, midi:, lo:, hi:, hit:, sent:, once:, curve:)
        build(lcm_period(page_loops(motion, moving)), plan:, seed: motion.seed) { |t| motion.moment(t, resting(plan)) }
      end

      # The second of its own loop at which each motion that +plan+ (a
      # Plan::React, or a Reaction with its +targets+) moves waits for it: 0,
      # or for a value where that starts (a hair before the end of a loop,
      # which is its start again).
      def resting(plan, targets = plan.targets)
        place = plan.turn == "value" ? Value.resting(plan) : 0.0
        targets.to_h { |motion| [motion, place * (motion.peak || (motion.every * (1 - 1e-8)))] }.compare_by_identity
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

      # The loops of the words and blocks of +motion+, each once: their
      # Plan::Words and Plan::Frames.
      def loops(motion)
        found = {}.compare_by_identity
        left = [motion]
        until left.empty?
          one = left.pop # (a still picture, or nil: what Asobi.motion is made from)
          next if !one.is_a?(Motion) || found.key?(one)

          found[one] = plan = one.plan
          plan.is_a?(Plan::Combine) ? left.concat(plan.parts) : left << plan.source
        end
        found.values.select { _1.is_a?(Plan::Word) || _1.is_a?(Plan::Frames) }
      end

      # The whole loop of +motion+ as Beats when everything in it is written
      # in beats, else nil.
      def whole_beats(motion)
        found = loops(motion).map(&:beats)
        return if found.empty? || found.any?(&:nil?)

        tempo = found.first.bpm
        Beats.new(motion.every * tempo / 60, tempo, motion.every)
      end

      # A number of seconds (more than 0), or a teaching error.
      def seconds(value, word, name, example)
        found = Check.number(value, word:, name:, example:, of: :time)
        unless found.positive? # (1r / 10**400 is 0 as a Float)
          raise Messages.error(ArgumentError, :need_positive, word:, name:, example:, got: value.inspect)
        end

        found
      end

      # A loop, checked: a Float of seconds, or the Beats it was given as.
      def length(value, word, name, example)
        found = seconds(value, word, name, example)
        value.is_a?(Beats) ? value : found
      end

      # The loop of a motion word: +every+ (seconds, a Float, or Beats, as
      # they are; the word's +default+ when nil), or +beats+ at the tempo now
      # (Beats, see Asobi::Tempo), never both. +example+ shows every:,
      # +in_beats+ shows beats:.
      #   Motion.period(:spin, nil, 8, 4, "spin(every: 4)", "spin(beats: 8)")   # 4.0 seconds at 120 bpm
      def period(word, every, beats, default, example, in_beats)
        return length(every.nil? ? default : every, word, :every, example) if beats.nil?
        unless every.nil?
          raise Messages.error(ArgumentError, :every_and_beats, word:, every: Check.shown(Beats.plain(every)), beats: Check.shown(beats),
                                                                 example: in_beats)
        end

        Tempo.beats(beats, word:, name: :beats, example: in_beats)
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

    # The picture at +t+ as a part of a combined picture: a Room (the part
    # with its room), or, for pictures put together, their block's answer
    # with Rooms for their own parts (so the rooms of the parts inside are
    # used, not one room around them all). Internal (Motion.combine).
    def roomy(t, range = nil)
      return Room.make(self, at(t), range) unless @plan.is_a?(Plan::Combine)

      Motion.quietly(@seed) do
        Motion.node_at(@plan.block.call(@plan.parts.map { _1.is_a?(Motion) ? _1.roomy(t, range) : _1 }), t)
      end
    end

    # The picture at page time +t+, with the motions in +rest+ (a Hash of
    # them, compare_by_identity) held on the clock of a reaction that has
    # not started, each at its second there (Motion.resting), +react+ seconds
    # later: 0 unless a trail's copy is drawn earlier (the picture of a D1
    # reaction before it plays, Plan::React). Rooms are not resolved. With
    # nothing in +rest+ it is at(t). Internal.
    def moment(t, rest, react = 0.0)
      Motion.quietly(@seed) do
        case (plan = @plan)
        when Plan::Word, Plan::Frames
          own = rest.key?(self) ? rest[self] + react : t
          next Motion.node_at(plan.step.call(own), t) if plan.kind_of?(Plan::Frames) && plan.kind == :motion

          node = plan.source.is_a?(Motion) ? Room.resolve(plan.source.moment(t, rest, react)) : plan.source
          node = Room.make(plan.source, node) if plan.is_a?(Plan::Frames) && plan.source.is_a?(Motion)
          plan.step.call(node, t, own)
        when Plan::Combine
          plan.block.call(plan.parts.map { _1.is_a?(Motion) ? _1.send(:roomy_moment, t, rest, react) : _1 })
        when Plan::Trail
          moment = lambda do |seconds|
            Room.resolve(plan.source.moment(plan.tidy ? seconds.round(9) : seconds, rest, react + seconds - t))
          end
          Motion.trail_layers(plan.count, plan.gap, t, moment)
        when Plan::React
          plan.source.moment(t, rest.merge(Motion.resting(plan)), react)
        end
      end
    end

    # This motion as a word gets it that takes the pictures of its group apart.
    # A pulse of a whole group from a point of it that moves with a value
    # (ring.pulse(from: :bottom), where the ring follows one) goes from that
    # point of the ring's room then, as it did up to 0.5.3 and as a still size
    # does (Value.by_room): each picture has a room of its own so. With +nested+
    # (for the words that leave the pictures in their places) only where there
    # is another value, around the pulse or in the ring, or a block of yours or
    # a trail around it: every place of one (each frame of the block) would
    # have all the places of the other again. Internal.
    def by_room(nested: false)
      return self unless held?

      node = roomy(0.0)
      if nested && !framed?
        root, (step,) = Value.whole(node)&.motion&.chain
        node = root unless step.is_a?(ValuePart::Follow) && step.part.motion.inner
      end
      pulse = node && Motion.pulse_at_value(node)
      pulse ? Motion.quietly(@seed) { around_room(pulse) } : self
    end

    # Each picture's room when this motion moves the pictures of a group
    # one by one alike (a motion word on a Many, or one_by_one): an Array
    # of Boxes (nil for an empty picture), or nil when it does not.
    def item_rooms
      return @item_rooms if defined?(@item_rooms)

      @item_rooms = Memo.during { Motion.item_rooms_of(self) }
    end

    # How far each of those pictures gets from the centre of its room (see
    # room_reach): an Array as item_rooms, or nil when that is nil.
    def item_reaches
      return @item_reaches if defined?(@item_reaches)

      @item_reaches = Memo.during { Motion.item_reaches_of(self) }
    end

    # How many times thicker a line put on the motion may get in it at any
    # moment of its loop: what it moves was made bigger (Style.thickest), and
    # a pulse to 2 doubles it (one to 2 across and 4 down: 4). For your own
    # block it is what its frames said as they were measured for the room
    # (Clock::Film#times), so no block runs again. +range+: as for room.
    def scale_bound(range = nil)
      (@scale_bounds ||= {})[range] ||= Memo.during { Motion.scale_of(self, range) }
    end

    # What this motion is made of: the pictures put together, or what its word
    # is on (none for one that reacts). Internal.
    def made_of
      case @plan
      when Plan::Combine then @plan.parts
      when Plan::Word, Plan::Frames, Plan::Trail then [@plan.source]
      else []
      end
    end

    # Is there a pulse in this motion that has another way (with_room)? Internal.
    def held? = defined?(@held) ? @held : (@held = !@rooms_way.nil? || made_of.any? { _1.is_a?(Motion) && _1.held? })

    # Is there a block of yours (animate), or a trail, around such a pulse?
    # Internal.
    def framed?
      whole = @plan.is_a?(Plan::Frames) || @plan.is_a?(Plan::Trail)
      made_of.any? { _1.is_a?(Motion) && _1.held? && (whole || _1.framed?) }
    end

    # This motion with +pulse+ in it (Motion.pulse_at_value) as it is around
    # the point of the room; itself when that is not in it. Internal.
    def around_room(pulse)
      parts = made_of
      changed = parts.map { _1.is_a?(Motion) && _1.held? ? _1.around_room(pulse) : _1 }
      made = if @rooms_way&.first.equal?(pulse) then @rooms_way.last.call
             elsif changed.zip(parts).all? { |one, other| one.equal?(other) } then return self
             elsif @plan.is_a?(Plan::Combine) then Motion.combine(changed, &@plan.block)
             else Motion.again(@plan, changed.first)
             end
      sent ? made.carrying(sent) : made
    end

    # +way+ makes the motion that +pulse+, in this one, is around the point of
    # its room (by_room); also what one_by_one staggers, which gives each
    # picture its own point. Internal.
    def with_room(pulse, &way)
      @rooms_way = [pulse, way]
      @stagger = ->(gap) { way.call.stagger_by(gap) }
      self
    end

    def staggerable? = !@stagger.nil?

    # This motion with its last word staggered (see one_by_one).
    def stagger_by(gap) = @stagger.call(gap)

    private

    def roomy_moment(t, rest, react)
      return moment(t, rest, react) if @plan.is_a?(Plan::Combine)

      Room.make(self, Room.resolve(moment(t, rest, react)))
    end

    # The room that +film+ measured; how much bigger its pictures got stays
    # with the motion too (frames_times).
    def told(film, range)
      box = film.box
      (@times ||= {})[range] = film.times if film.is_a?(Clock::Film)
      box
    end

    # The picture at +t+ (+at_end+: the end of the loop) with its Rooms as
    # they are: at resolves them. For Clock::MotionFilm.
    def roomed(t, at_end)
      Thread.current[LOOP_END] = true if at_end
      Motion.quietly(@seed) { Motion.node_at(@function.call(t), t) }
    ensure
      Thread.current[LOOP_END] = nil if at_end
    end

    def setup(every, function, stagger, plan, seed = nil)
      @every = every
      @function = function
      @stagger = stagger
      @plan = plan
      # Each motion takes one seed from the run's random sequence when it is
      # made, so it is the same in every evaluation of the same sketch.
      @seed = seed || ::Random.new(Asobi::Random.next_seed).rand(1 << 64)
    end

    # [every, peak] of this motion as a word a reaction moves (D1): its own
    # loop, and its farthest point unless staggered.
    def own_peak
      far = plan.is_a?(Plan::Word) && plan.farthest && !plan.stagger ? plan.every * plan.farthest : nil
      [plan.every, far]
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
  # Beats become seconds when the word is called, so write bpm first. (Only
  # a loop in beats follows beats that come from outside: Asobi::Tempo.)
  #
  # Each takes ease: too, how it goes along its way (Asobi::Ease: :smooth,
  # :linear, :snap, :bounce):  flower.spin(beats: 4, ease: :snap) turns
  # once on the beat and waits. Without it, each moves as in 0.3.
  module Art
    # Turn round and round, once every +every+ seconds.
    def spin(every_ = nil, every: nil, beats: nil, clockwise: true, ease: nil)
      period = Motion.period(:spin, every.nil? ? every_ : every, beats, 4, "spin(every: 4)", "spin(beats: 8)")
      eased = Ease.check(ease, word: :spin, default: :linear)
      sign = clockwise ? 1 : -1
      params = Motion.eased(clockwise ? {} : { clockwise: false }, eased)
      Motion.word(self, period, is: :spin, params:) do |art, p|
        Asobi.transform(art, Affine.rotate(sign * 360.0 * (eased ? Ease.at(eased, p) : p)))
      end
    end

    # Grow to +to+ times the size and back. With width: or height:, grow
    # one way more than the other (as scale does: what is not given is
    # +to+, or 1); with from:, from that point of the picture (its box, where
    # its value is; for a picture in motion its room), not the origin:
    #   bar.pulse(height: 4, from: :bottom)   grows up from its foot
    # After one_by_one, each picture grows from its own point.
    def pulse(every_ = nil, every: nil, beats: nil, to: nil, width: nil, height: nil, from: :origin, ease: nil)
      period = Motion.period(:pulse, every.nil? ? every_ : every, beats, 1, "pulse(every: 1, to: 1.2)", "pulse(beats: 1)")
      to = 1.2 if to.nil? && width.nil? && height.nil?
      Check.number(to, word: :pulse, name: :to, example: "pulse(every: 1, to: 1.2)", min: 0) unless to.nil?
      example = "pulse(height: 4, from: :bottom)"
      Check.number(width, word: :pulse, name: :width, example:, min: 0) unless width.nil?
      Check.number(height, word: :pulse, name: :height, example:, min: 0) unless height.nil?
      anchor = Anchor.check(from, word: :pulse, name: :from, example:)
      eased = Ease.check(ease, word: :pulse, default: :smooth)
      w = width || to || 1
      h = height || to || 1
      still = Motion.reach(self)
      homed, back = Value.alone(still, anchor) if anchor.is_a?(Symbol) && anchor != :origin
      around_room = lambda do
        params = Motion.eased({ to: w.to_f }, eased)
        params[:height] = h.to_f unless h.to_f == w.to_f
        point = Motion.anchor_point(anchor) { Motion.extent(self) }
        params.merge!(from: anchor) if anchor.is_a?(Symbol) ? anchor != :origin : point
        params[:point] = point if point
        Motion.word(self, period, farthest: 0.5, is: :pulse, params:) do |art, p, alone|
          around = alone ? Motion.anchor_point(anchor) { art.box(IDENTITY) } : point
          Asobi.transform(art, Motion.pulse_matrix(w, h, Ease.there_and_back(eased, p), around))
        end
      end
      return around_room.call unless back

      pulse = homed.pulse(every: period, width: w, height: h, from:, ease:)
      Asobi.change(pulse) { |art| back.call(art, Motion.pulsed_room(still, anchor, w, h)) }.with_room(pulse, &around_room)
    end

    # Rock +by+ degrees one way, then the other.
    def sway(every_ = nil, every: nil, beats: nil, by: 10, ease: nil)
      period = Motion.period(:sway, every.nil? ? every_ : every, beats, 2, "sway(every: 2, by: 10)", "sway(beats: 4)")
      Check.number(by, word: :sway, name: :by, example: "sway(every: 2, by: 10)")
      eased = Ease.check(ease, word: :sway, default: :smooth)
      # farthest a quarter of the way in, then back, then the other way;
      # with an ease, where its first swing ends (each swing half the loop,
      # upright at 0 seconds: see Ease.sway)
      farthest = eased ? (1 - Ease.half(eased)) / 2 : 0.25
      Motion.word(self, period, farthest:, is: :sway, params: Motion.eased({ by: by.to_f }, eased)) do |art, p|
        Asobi.transform(art, Affine.rotate(eased ? by * Ease.sway(eased, p) : by * Math.sin(2 * Math::PI * p)))
      end
    end

    # Go round a circle of +radius+ (clockwise from the top). Without
    # radius:, twice the picture's size (its larger side).
    def orbit(radius_ = nil, radius: radius_, every: nil, beats: nil, ease: nil)
      period = Motion.period(:orbit, every, beats, 4, "orbit(radius: 40, every: 4)", "orbit(radius: 40, beats: 8)")
      if radius.nil?
        box = Motion.extent(self)
        radius = box ? [box.width, box.height].max : 20.0
      end
      Check.number(radius, word: :orbit, name: :radius, example: "orbit(radius: 40, every: 4)", min: 0)
      eased = Ease.check(ease, word: :orbit, default: :linear)
      Motion.word(self, period, is: :orbit, params: Motion.eased({ radius: radius.to_f }, eased)) do |art, p|
        x, y = Geometry.polar(radius, 360.0 * (eased ? Ease.at(eased, p) : p))
        Asobi.transform(art, Affine.translate(x, y))
      end
    end

    # Fade to +to+ (0 is invisible, 1 is solid) and back.
    # With +from:+, fades from +from+ to +to+ (1 if left out) and back,
    # replacing any opacity the picture already had. Without +from:+,
    # multiplies the picture's own opacity from 1 to +to+ (0.2 if left out).
    def fade(every_ = nil, every: nil, beats: nil, from: nil, to: nil, ease: nil)
      period = Motion.period(:fade, every.nil? ? every_ : every, beats, 2, "fade(every: 2, to: 0.2)", "fade(beats: 4)")
      if from.nil?
        target = to.nil? ? 0.2 : Check.number(to, word: :fade, name: :to, example: "fade(every: 2, to: 0.2)", min: 0, max: 1)
        eased = Ease.check(ease, word: :fade, default: :smooth)
        Motion.word(self, period, farthest: 0.5, is: :fade, params: Motion.eased({ to: target.to_f }, eased)) do |art, p|
          amount = (1 - (1 - target) * Ease.there_and_back(eased, p)).round(9) # so fade(to: 0.2) reaches exactly 0.2
          next art if amount == 1

          Asobi.restyle(art) { |s| s.merge(opacity: (s[:opacity] || 1.0) * amount) }
        end
      else
        example = "fade(from: 0, to: 1, every: 2)"
        start = Check.number(from, word: :fade, name: :from, example:, min: 0, max: 1)
        target = to.nil? ? 1.0 : Check.number(to, word: :fade, name: :to, example:, min: 0, max: 1)
        eased = Ease.check(ease, word: :fade, default: :smooth)
        params = Motion.eased({ from: start.to_f, to: target.to_f }, eased)
        Motion.word(self, period, farthest: 0.5, is: :fade, params:) do |art, p|
          amount = (start + (target - start) * Ease.there_and_back(eased, p)).round(9)
          Asobi.restyle(art) { |s| s.merge(opacity: amount) }
        end
      end
    end

    # Stay at +from+ (0, invisible, by default) at rest, jump to +to+ (1)
    # when it starts, and fade back down to +from+. Built for beats, clicks
    # and keys (on_beat, when_clicked), and blinks on the clock too. With
    # an ease, it falls back that way (flash(ease: :snap): a short strobe).
    #   dot.flash.on_beat(:music)
    #   ring.flash(from: 0.15, every: 0.4).on_beat(:music)
    def flash(every_ = nil, every: nil, beats: nil, from: 0, to: 1, ease: nil)
      period = Motion.period(:flash, every.nil? ? every_ : every, beats, 0.5, "flash(every: 0.5)", "flash(beats: 1)")
      example = "flash(every: 0.5, from: 0, to: 1)"
      start = Check.number(from, word: :flash, name: :from, example:, min: 0, max: 1)
      target = Check.number(to, word: :flash, name: :to, example:, min: 0, max: 1)
      eased = Ease.check(ease, word: :flash)
      Motion.word(self, period, is: :flash, params: Motion.eased({ from: start.to_f, to: target.to_f }, eased)) do |art, p|
        fall = eased ? 1 - Ease.at(eased, p) : (1 - p)**2
        amount = (p.zero? ? start : start + (target - start) * fall).round(9)
        Asobi.restyle(art) { |s| s.merge(opacity: amount) }
      end
    end

    # Jump +height+ up and fall back, like a ball: slow at the top, fast
    # near the ground. With an ease, it goes up and comes down that way
    # (ease: :bounce bounces at the top, and on the floor).
    def bounce(height_ = nil, height: height_ || 20, every: nil, beats: nil, ease: nil)
      period = Motion.period(:bounce, every, beats, 1, "bounce(height: 20, every: 1)", "bounce(height: 20, beats: 2)")
      Check.number(height, word: :bounce, name: :height, example: "bounce(height: 20, every: 1)")
      eased = Ease.check(ease, word: :bounce)
      Motion.word(self, period, farthest: 0.5, is: :bounce, params: Motion.eased({ height: height.to_f }, eased)) do |art, p|
        Asobi.transform(art, Affine.translate(0, eased ? -height * Ease.trip(eased, p) : -height * 4 * p * (1 - p)))
      end
    end

    # Go there and come back, smoothly. With nothing given, to the right by
    # the picture's width.
    def drift(right_ = nil, right: right_, left: nil, up: nil, down: nil, every: nil, beats: nil, ease: nil)
      period = Motion.period(:drift, every, beats, 4, "drift(right: 40, every: 4)", "drift(right: 40, beats: 8)")
      if [right, left, up, down].all?(&:nil?)
        box = Motion.extent(self)
        right = box ? box.width : 0
      end
      amounts = { right:, left:, up:, down: }.transform_values { _1 || 0 }
      amounts.each { |name, v| Check.number(v, word: :drift, name:, example: "drift(right: 40, every: 4)") }
      eased = Ease.check(ease, word: :drift, default: :smooth)
      dx = amounts[:right] - amounts[:left]
      dy = amounts[:down] - amounts[:up]
      Motion.word(self, period, farthest: 0.5, is: :drift, params: Motion.eased({ dx: dx.to_f, dy: dy.to_f }, eased)) do |art, p|
        s = Ease.there_and_back(eased, p)
        Asobi.transform(art, Affine.translate(dx * s, dy * s))
      end
    end

    # Change colour from +from+ (black if not given) to +to+ and back.
    #   shift_color(:gold)           black, gold, black ...
    #   shift_color(:navy, :gold)    navy, gold, navy ...
    # Three colours or more go round in the order given, back to the first,
    # each its share of the loop (with ease: :smooth unless another is
    # given); then from: and to: are not for them:
    #   shift_color(:magenta, :cyan, :gold, beats: 3)   a colour a beat
    # With all: true the colour wins inside a group too, as colored(all: true).
    def shift_color(*colors, from: nil, to: nil, every: nil, beats: nil, all: false, ease: nil)
      if colors.size > 2
        raise Messages.error(ArgumentError, :colors_and_from_to) unless from.nil? && to.nil?
      else
        first, second = colors
        if second.nil?
          to ||= first
        else
          from ||= first
          to ||= second
        end
        from ||= :black
        to ||= :crimson
        colors = [from, to]
      end
      period = Motion.period(:shift_color, every, beats, 4, "shift_color(to: :crimson, every: 4)",
                             "shift_color(:navy, :gold, beats: 8)")
      css = colors.map do |color|
        raise Messages.error(TypeError, :value_in_shift, got: color.code, follow: color.bare.follow) if color.is_a?(Value)

        Color.css(color)
      end
      all = Asobi.all_option(all, word: :shift_color, example: "row.shift_color(:navy, :gold, all: true)")
      eased = Ease.check(ease, word: :shift_color, default: :smooth)
      source = Motion.reach(self)
      if all && !source.is_a?(Motion)
        # On a still picture the colours inside are cleared once, here, not
        # at every frame. When nothing inside follows the colour after that
        # (no lines: clearing again changes nothing), each frame only paints
        # the outside, as without all:.
        source = Asobi.clear_paint(source, nil)
        all = !Asobi.clear_paint(source, "black").equal?(source)
      end
      params = { from: css[0], to: css[1] }
      params[:more] = css.drop(2).freeze if css.size > 2
      params = Motion.eased(params, eased).merge(all:)
      # farthest: the last colour (with two, the second)
      farthest = (css.size - 1.0) / css.size
      colors = css.size > 2 ? css : colors.map { Motion.own(_1) } # (two as given, as 0.3 mixed them)
      Motion.word(source, period, farthest:, is: :shift_color, params:) do |art, p|
        Asobi.paint(art, [Motion.shift_mix(colors, p, eased)], all:)
      end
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
      watched = false
      Motion.word(self, period) do |art, t|
        next block.call(art, t) if watched

        answer = Outside.watching(block, self, t) { block.call(art, t) }
        watched = true # (not after an error: it is one the next time, too)
        answer
      end
    end

    # Only a picture in motion can be staggered: see Motion#one_by_one.
    def one_by_one(*, **)
      raise Messages.error(ArgumentError, :no_motion_word)
    end
  end

  # An animate block that moves its picture with something of its own
  # outside (n += 1; c.move(right: n)): the first look at a picture makes a
  # few of its frames, the whole reel all of them, another way of drawing
  # them again, so n is never the number of the frame. The error says to use
  # t. A block may change what it likes outside when its picture stays the
  # same for the same t (a count of its calls, something kept for later).
  module Outside
    MOST = 200 # things looked at, on either side of a call
    SKIPPED = [Node, Motion, Module, Proc, Method, UnboundMethod, Binding, IO, Thread].freeze

    class << self
      # The block's answer (yield: its first call), and the error when it
      # has changed something outside +block+ and its picture of +thing+ at
      # +t+ goes with that. A block that changes nothing is called this once
      # only; after the others, everything outside is put back as it was.
      def watching(block, thing, t)
        before = seen_from(block)&.transform_values { |things| things.map { mark(_1) } }
        answer = yield
        return answer unless before

        seen = seen_from(block)
        names = seen.keys.reject { |name| before[name] == seen[name].map { mark(_1) } }
        return answer if names.empty? || steady?(block, seen, thing, t)

        error = Messages.error(ArgumentError, :moved_from_outside, names: names.join(", "))
        error.instance_variable_set(:@asobi_at, block.source_location)
        raise error
      end

      private

      # Is the block's picture the same with what its last call left
      # outside? (Where it is another one every time, whatever is outside,
      # as with rand, that is not why.)
      def steady?(block, seen, thing, t)
        source = Motion.reach(thing)
        source = source.at(0.0) if source.is_a?(Motion)
        picture = -> { Motion.quietly(0) { Motion.node_at(block.call(source, t), 0.0) } }
        back = way_back(block, seen)
        one = picture.call
        return true if same?(one, picture.call)

        back.call
        !same?(one, picture.call)
      ensure
        back&.call
      end

      # What +block+ can change, by name: the local variables around it and
      # the instance variables of its self, each with what is in it (nil:
      # a method made into a block has none to see).
      def seen_from(block)
        around = block.binding
        me = around.receiver
        found = around.local_variables.to_h { |name| [name, around.local_variable_get(name)] }
        me.instance_variables.each { |name| found[name] = me.instance_variable_get(name) } if Object === me && !skipped?(me)
        @left = MOST
        found.transform_values { |value| [value, *inside(value, 3)] }
      rescue ArgumentError
        nil
      end

      # Puts what is +seen+ from +block+ back as it is now.
      def way_back(block, seen)
        around = block.binding
        held = seen.values.flatten(1).uniq(&:__id__).filter_map { |thing| [thing, contents(thing)] unless thing.frozen? }
        lambda do
          held.each { |thing, contents| fill(thing, contents) if contents }
          seen.each do |name, (value, *)|
            name.start_with?("@") ? around.receiver.instance_variable_set(name, value) : around.local_variable_set(name, value)
          end
        end
      end

      def contents(thing)
        case thing
        when Array, Hash, String then thing.dup
        when Struct then thing.to_a
        else thing.instance_variables.to_h { |name| [name, thing.instance_variable_get(name)] } if parts_of(thing)
        end
      end

      def fill(thing, contents)
        case thing
        when Array, Hash, String then thing.replace(contents)
        when Struct then contents.each_with_index { |value, i| thing[i] = value }
        else contents.each { |name, value| thing.instance_variable_set(name, value) }
        end
      end

      # What is in +thing+, +deep+ levels down: lists, and your own objects.
      def inside(thing, deep)
        parts = parts_of(thing)
        return [] if parts.nil? || deep.zero?

        parts = parts.first(@left)
        @left -= parts.size
        parts + parts.flat_map { inside(_1, deep - 1) }
      end

      def parts_of(thing)
        case thing
        when Array then thing
        when Hash then thing.first(@left).flatten(1)
        when Struct then thing.to_a
        when Numeric, String, Symbol, nil, true, false then nil
        else thing.instance_variables.map { |name| thing.instance_variable_get(name) } if Object === thing && !skipped?(thing)
        end
      end

      # +thing+ as it is now: a number or a text itself, a list which one it
      # is and how long, another thing which one.
      def mark(thing)
        case thing
        when Numeric, Symbol, nil, true, false then thing
        when String then thing.dup
        when Array, Hash then [thing.__id__, thing.size]
        else thing.__id__
        end
      end

      def skipped?(thing) = SKIPPED.any? { _1 === thing }

      # Are two pictures the same? What cannot be told apart from outside
      # (a block in one) counts as the same.
      def same?(a, b, met = {}.compare_by_identity)
        return true if a.equal?(b)
        return a == b || (a != a && b != b) if a.is_a?(Numeric) && b.is_a?(Numeric)
        return false unless a.instance_of?(b.class)
        return true if a.is_a?(Proc) || a.is_a?(Method) || met[a].equal?(b)
        return a == b if a.is_a?(String) || a.is_a?(Symbol) || a.is_a?(Numeric)

        met[a] = b
        case a
        when Array then a.size == b.size && a.zip(b).all? { |x, y| same?(x, y, met) }
        when Hash then same?(a.to_a, b.to_a, met)
        when Data, Struct then a.class.members.all? { |name| same?(a.public_send(name), b.public_send(name), met) }
        else a.instance_variables.all? { |name| same?(a.instance_variable_get(name), b.instance_variable_get(name), met) }
        end
      end
    end
  end

  class << self
    # 0 at the start of a loop, 1 halfway, 0 again at the end; smooth.
    def swell(phase) = (1 - Math.cos(2 * Math::PI * phase)) / 2

    # art.rb's versions are replaced (not wrapped) by the ones below.
    remove_method :art, :pair, :stack, :gather, :change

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
      return block.call(a, b) if a.is_a?(Node) && b.is_a?(Node) # still pictures: no motion to make

      Motion.combine([Motion.reach(a), Motion.reach(b)]) { |(x, y)| block.call(x, y) }
    end

    def stack(a, b, way)
      return Many.new(way == :on ? [b, a] : [a, b]) if a.is_a?(Node) && b.is_a?(Node)

      Motion.stack(Motion.reach(a), Motion.reach(b), way)
    end

    def gather(things, as: nil, &block)
      items = things.to_a
      return Motion.combine([as]) { |(shape)| gather(items, as: shape, &block) } if as.is_a?(Motion)

      Motion.combine(items.map { Motion.reach(_1, as:) }, &block)
    end

    def change(thing, &block)
      return block.call(thing) if thing.is_a?(Node) # a still picture: no motion to make

      Motion.combine([Motion.reach(thing)]) { |(art)| block.call(art) }
    end
  end

  Messages.add(:moved_from_outside,
               en: "The block of animate moves its picture with %{names}, from outside the block. The frames are not always made in the " \
                   "order you see them, so it would jump. Use t, which goes from 0 to 1, like c.move(right: t * 120)",
               ja: "animate のブロックが、外の変数 %{names} を変えながら絵を動かしています。コマは見せる順に作られるとは限らないので、" \
                   "絵が飛びます。0 から 1 へ進む t を使って動かしてください。例：c.move(right: t * 120)")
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
