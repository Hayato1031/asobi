# frozen_string_literal: true

module Asobi
  # A value: a number from 0 to 1 that changes in the browser while the
  # picture plays, and never runs Ruby again (DESIGN.md section 16, D2).
  # by, on_beat, when_pressed, on_osc and on_midi, written without a receiver,
  # make one (see Asobi::Values):
  #
  #   knob = by(:slider, :size)          a slider named size: 0 to 1, 0 at first
  #   by(:slider, :size, start: 0.5)     the same slider, starting half way (0.5.0)
  #   by(:mouse_x), by(:mic, :low)       what flower.spin.by(:mouse_x) follows
  #   on_beat, on_beat(:music)           1 on each beat, back to 0 in half a second
  #   when_pressed("1")                  1 when the key is pressed, back to 0 in half a second
  #   when_pressed("1", toggle: true)    each press switches it between 0 and 1, smoothly
  #   by(:music, bands: 32)              32 values (a frozen Array), one for each band of the sound, the lowest first
  #   by(:osc, "/bass")                  the first number OSC sends to /bass (0.4.1, DESIGN.md section 17), 0 at first
  #   by(:osc, "/note", in: 0..127)      the same, from 0..127 to 0 to 1
  #   on_osc("/kick")                    1 each time OSC sends to /kick, back to 0 in half a second
  #   by(:midi, cc: 21)                  a knob of a MIDI controller (0.6.0, DESIGN.md section 19), 0 until it is turned
  #   by(:midi, note: 36)                how hard a pad or key is held, 0 when it is let go
  #   on_midi(note: 36)                  1 each time it is hit, back to 0 in half a second (toggle: true, a switch)
  #
  # Written after a motion, by picks the motion's frame by the value, as
  # by(:mouse_x) does (see Motion#by), so one value can move many pictures:
  #
  #   flower.pulse(to: 3).by(knob)
  #   dot.spin.by(knob)
  #
  # From 0.5.0 on it also stands where a picture word takes a number, and
  # sums with it are values too (DESIGN.md section 18):
  #
  #   circle(10 + knob * 40)
  #   star.move(right: by(:mouse_x) * 50, down: by(:mouse_y) * 50)
  #   show flower, glitch: knob * 0.5
  #
  # In Ruby a value is only where it comes from and the sum done with it: a
  # small frozen Data, and the same writing is the same value (==). It is
  # not a number of Ruby's: nobody knows it before the picture plays, so
  # asking for it now (knob > 0.5, knob.round) is a teaching error. One sum
  # follows one value (knob * on_beat is an error too). Where a slider starts
  # is not in its value: Values keeps it with the name (Values.start), so a
  # slider is the same value with start: and without.
  #
  #   source  "slider", "mouse_x", "mouse_y", "mic", "music", "beat", "key",
  #           "toggle" (a key that switches), "osc" (a number OSC sends),
  #           "osc_hit" (OSC sending at all: on_osc), "midi" (a knob, a pad
  #           held), "midi_hit" and "midi_toggle" (on_midi), or "midi_clock"
  #           (on_midi(:clock), for bpm alone)
  #   args    what the source needs: a slider's name ("size"), the part of
  #           a sound ("low", "mid", "high" or "pitch"; none for how loud),
  #           where a beat is heard ("mic" or "music"), a key ("1"); for
  #           one band of a sound (source "band"), the sound, the band and
  #           how many bands there are (["music", 3, 32]: the fourth of
  #           by(:music, bands: 32)); for OSC, the address ("/bass"), and
  #           the ends of in: when it has one (["/note", 0, 127]); for
  #           MIDI, its name (["cc:21"]: Asobi::Midi)
  #   sum     what is done with it, or nil for the value itself: a frozen
  #           Array of the operator (see Sums.work) and what it works on,
  #           numbers and Arrays like it, with :v for the value.
  #           10 + low * 40 is [:+, 10, [:*, :v, 40]]. It is only data:
  #           Ruby works it out (at), and the browser never gets it.
  #
  # A value keeps the numbers of its sum where the pictures of a word are
  # drawn (Sums::PLACES), worked out where the sum is written: a sum that
  # is no number somewhere teaches on that very line.
  Value = Data.define(:source, :args, :sum) do
    alias_method :keep, :initialize # Data's own, which keeps what it is given

    def initialize(source:, args: [], sum: nil)
      source = -source.to_s
      args = args.map { _1.is_a?(String) ? -_1 : _1 }.freeze
      sum = Sums.kept(sum)
      @steps = Sums.steps(sum)
      @numbers = sum ? Sums.numbers(Value.new(source:, args:), sum) : Sums::PLACES
      keep(source:, args:, sum:)
    end

    def with(**changes) = self.class.new(**to_h, **changes) # as Step's: Ruby 3.2's own keeps no numbers

    # +value+ with +sum+ done with it, when its numbers and steps are known
    # already (Sums.made).
    def self.made(value, sum, numbers, steps) = allocate.__send__(:made, value, sum, numbers, steps)

    def made(value, sum, numbers, steps)
      @numbers = numbers
      @steps = steps
      keep(source: value.source, args: value.args, sum:)
      self
    end
    private :made

    # Its numbers at the 61 places (Sums::PLACES), as Floats, or the colours
    # of an hsl. Internal, as steps is: how often its sum works something out.
    attr_reader :numbers, :steps

    # #<asobi value: slider "size">, #<asobi value: mic low>,
    # #<asobi value: osc "/note" in 0..127>, #<asobi value: on_osc "/kick">,
    # #<asobi value: 10 + music low * 40>
    def inspect
      shown = (banded? ? shown_args : [shown_source, *shown_args]).join(" ")
      "#<asobi value: #{sum ? Sums.written(sum, shown, 4.5) : shown}>"
    end
    alias_method :to_s, :inspect

    # How it is written: by(:slider, :size), on_beat(:music),
    # when_pressed("1", toggle: true), by(:osc, "/note", in: 0..127),
    # on_osc("/kick"), 10 + by(:music, :low) * 40. The teaching errors show
    # it, and read as Ruby again it makes the same value.
    def code = sum ? Sums.written(sum, bare_code, 5) : bare_code

    # How a motion follows it: by(:music, :low), as in star.spin.by(:music,
    # :low). A sum, one band, a beat ... are values and nothing shorter:
    # by(by(:music, :low) * 2).
    def follow = sum || banded? || !bare_code.start_with?("by(") ? "by(#{code})" : code

    # The value itself, without its sum: by(:music, :low) of 10 + by(:music, :low) * 40.
    def bare = sum ? Value.new(source:, args:) : self

    # Does it follow the same thing as +other+ (a value), whatever the sums?
    def same_source?(other) = source == other.source && args == other.args

    # Is it a colour, hsl(low * 360, 90, 60)?
    def color? = !sum.nil? && sum.first == :hsl

    # The number it is when what it follows is at +v+ (0 to 1).
    def at(v) = sum ? Sums.at(self, v) : v

    # What its sum makes of the value, as by and the screen effects give it to
    # the browser, which gets no sums: the numbers of the 61 places, kept
    # from 0 to 1, or the first and the last when a straight line runs
    # through them all. nil without a sum, and when nothing changes by it.
    def curve
      return unless sum

      line = numbers.map { _1.clamp(0.0, 1.0) }
      first, *, last = line
      straight = line.each_with_index.all? { |n, i| (first + ((last - first) * Sums::PLACES[i]) - n).abs < 1e-5 }
      line = (straight ? [first, last] : line).map { Canvas.exact(_1.round(5)) }
      line unless line == [0, 1]
    end

    # Is it one band of a sound (an element of by(:music, bands: 32))?
    def banded? = source == "band"

    # Does it follow OSC (by(:osc, ...) or on_osc)?
    def osc? = source == "osc" || source == "osc_hit"

    # The knob, pad or key of a MIDI controller it follows (Asobi::Midi), else nil.
    def midi = (args.first if %w[midi midi_hit midi_toggle].include?(source))

    # The key, or the pad, that switches it (toggle: true), else nil.
    def switch = (args.first if %w[toggle midi_toggle].include?(source))

    # The fields of the reaction it makes after a motion (Motion#by, and
    # the react of a reel): { slider: "size" }, { beat: "mic" },
    # { key: "1" }, { key: "1", toggle: true }, or, as by(:mic, :low)
    # always made, { from: "mic", what: "low" }; one band of a sound is
    # { from: "music", band: 3, bands: 32 }; OSC is { osc: "/bass" },
    # { osc: "/note", lo: 0, hi: 127 } (in: 0..127) or, for on_osc,
    # { osc: "/kick", hit: true }; MIDI is { midi: "cc:21" }, and for on_midi
    # { midi: "note:36", hit: true } (toggle: true too, for a switch). Its
    # sum is not in them (see curve). on_midi(:clock) makes none: it is for bpm.
    def reaction
      name = args.first
      return { from: args[0], band: args[1], bands: args[2] } if banded?

      case source
      when "slider" then { slider: name }
      when "beat" then { beat: name }
      when "key" then { key: name }
      when "toggle" then { key: name, toggle: true }
      when "osc" then ranged? ? { osc: name, lo: args[1], hi: args[2] } : { osc: name }
      when "osc_hit" then { osc: name, hit: true }
      when "midi" then { midi: name }
      when "midi_hit" then { midi: name, hit: true }
      when "midi_toggle" then { midi: name, hit: true, toggle: true }
      when "midi_clock" then raise Midi.clock_elsewhere
      else { from: source, what: name }
      end
    end

    # Sums, with numbers and with the same value again. / never rounds:
    # low / 3 is a third of it.
    def +(other) = Sums.of(:+, self, other)
    def -(other) = Sums.of(:-, self, other)
    def *(other) = Sums.of(:*, self, other)
    def /(other) = Sums.of(:/, self, other)
    def **(other) = Sums.of(:**, self, other)
    def fdiv(other) = self / other
    def +@ = self
    def -@ = Sums.alone(:-@, self)
    def abs = Sums.alone(:abs, self)

    # Kept from one number to another: (low * 40).clamp(0, 30), clamp(0..30).
    # An open end is no limit there: clamp(0..).
    def clamp(*limits) = Sums.clamp(self, limits)

    # 2 * knob: Ruby asks the value to make 2 into something it can
    # multiply by.
    def coerce(other) = [Sums::Left.new(other), self]

    private

    def bare_code
      name = args.first
      case source
      when "slider" then "by(:slider, #{name.to_sym.inspect})"
      when "beat" then name == "mic" ? "on_beat" : "on_beat(:#{name})"
      when "key" then "when_pressed(#{name.inspect})"
      when "toggle" then "when_pressed(#{name.inspect}, toggle: true)"
      when "band" then "by(:#{args[0]}, bands: #{args[2]})[#{args[1]}]"
      when "osc" then ranged? ? "by(:osc, #{name.inspect}, in: #{args[1]}..#{args[2]})" : "by(:osc, #{name.inspect})"
      when "osc_hit" then "on_osc(#{name.inspect})"
      when "midi" then "by(:midi, #{Midi.written(name)})"
      when "midi_hit", "midi_toggle", "midi_clock"
        given = [Midi.written(name), ("toggle: true" if source == "midi_toggle")].compact.reject(&:empty?)
        given.empty? ? "on_midi" : "on_midi(#{given.join(", ")})"
      else "by(#{[source, *args].map { ":#{_1}" }.join(", ")})"
      end
    end

    # Does it turn its numbers from a range of its own (in: 0..127)?
    def ranged? = source == "osc" && args.size == 3

    # The source as inspect names it: on_osc for OSC sending at all, on_midi
    # for a pad that is hit.
    def shown_source = { "osc_hit" => "on_osc", "midi_hit" => "on_midi", "midi_clock" => "on_midi", "midi_toggle" => "toggle" }.fetch(source, source)

    # Names, keys and addresses as written (in quotes); the other arguments
    # are words; the ends of in: as a range.
    def shown_args
      return ["#{args[0]} band #{args[1]} of #{args[2]}"] if banded?
      return [args[0].inspect, "in", "#{args[1]}..#{args[2]}"] if ranged?

      %w[slider key toggle osc osc_hit].include?(source) ? args.map(&:inspect) : args
    end
  end

  class Value
    # A slider's name: a letter first, then letters, marks, digits, spaces,
    # _ and -, not ending in a space (DESIGN.md section 16, 上限). The
    # browser's check.js keeps the same rule.
    SLIDER_NAME = /\A\p{L}(?:[\p{L}\p{M}\p{Nd} _-]*[\p{L}\p{M}\p{Nd}_-])?\z/
    # The most characters in a slider's name, as a browser counts them
    # (Canvas.length: a character outside the Basic Multilingual Plane is 2).
    LONGEST_NAME = 32
    # The most bands of a sound by(:music, bands: n) makes (Canvas::MAX_BANDS).
    MAX_BANDS = 64
    # An OSC address (DESIGN.md section 17): a / first, then letters,
    # digits, _ - . and /, 64 characters in all at most. The browser's
    # check.js keeps the same rule.
    OSC_ADDRESS = %r{\A/[A-Za-z0-9_./-]{1,63}\z}

    class << self
      # The value of by(+source+, +what+): a slider and its name (with
      # +start+, its start:), the pointer, a sound and its part, or OSC and
      # its address (with +range+, the in: of by(:osc, "/note", in: 0..127)),
      # with the teaching errors of Motion#by. +range+ goes with :osc alone
      # (:in_only_osc), +start+ with :slider (:bad_start), and +midi+ (cc:,
      # note: and channel:, those that were written) with :midi (:midi_only).
      def by(source, what = nil, range = nil, start = nil, midi = {})
        from = Reactions.value_source(source)
        no_start!(source, what, start, in: range, **midi) unless from == "slider"
        Midi.none!(midi, written(source, what, **midi)) unless from == "midi"
        return osc(what, range) if from == "osc"

        no_range!(source, what, range, **midi)
        return new(source: "midi", args: [Midi.followed(what, midi)]) if from == "midi"
        return slider(what, start) if from == "slider"

        part = Reactions.sound_part(from, what)
        new(source: from, args: part ? [part] : [])
      end

      # The bands of a sound: by(+from+, bands: +n+), a frozen Array of +n+
      # values (1 to 64), the lowest sound first. Band j is the value
      # Value.new(source: "band", args: ["music", j, n]), also a mic's. +from+ must
      # be :mic or :music, with no +what+ (the part of the sound): the
      # bands are the parts. Teaching errors: :bands_need_sound, and
      # need_whole or need_between for +n+; an in: (+range+) is
      # :in_only_osc, a +start+ :bad_start, and +midi+ (cc: ...) :midi_only.
      def bands(from, n, what = nil, range = nil, start = nil, midi = {})
        source = Reactions.value_source(from)
        unless %w[mic music].include?(source) && what.nil?
          raise Messages.error(ArgumentError, :bands_need_sound, got: written(from, what, bands: n))
        end
        no_range!(from, what, range, bands: n)
        no_start!(from, what, start, bands: n)
        Midi.none!(midi, written(from, what, bands: n, **midi))

        example = "by(:music, bands: 32)"
        count = Check.whole(n, word: :by, name: :bands, example:, min: 1)
        Check.number(count, word: :by, name: :bands, example:, min: 1, max: MAX_BANDS)
        Array.new(count) { new(source: "band", args: [source, _1, count]) }.freeze
      end

      # What Motion#by follows: +thing+ itself when it is a value (alone),
      # else the value of by(+thing+, +what+) (+range+: its in:, +start+: its
      # start:, +midi+: its cc:, note: and channel:). A value given whole takes
      # none of them (they belong inside by(:osc, ...), by(:slider, ...) and
      # by(:midi, ...)).
      def of(thing, what, range = nil, start = nil, midi = {})
        return by(thing, what, range, start, midi) unless thing.is_a?(Value) && what.nil?

        no_range!(thing, what, range)
        no_start!(thing, what, start)
        Midi.none!(midi, written(thing, what, **midi))
        return thing unless thing.color?

        raise Messages.error(ArgumentError, :bad_value_source, got: thing.code, sources: Reactions.list(Reactions::VALUE_SOURCES))
      end

      # Where +curve+ (Value#curve, or nil) takes +v+, from 0 to 1, as the
      # browser reads it.
      def along(curve, v)
        return v unless curve

        at = v * (curve.size - 1)
        i = [at.floor, curve.size - 2].min
        curve[i] + ((curve[i + 1] - curve[i]) * (at - i))
      end

      # Where the value that +reaction+ (a Reaction or a Plan::React) follows
      # turns its motion to before anything happens: 0, or where its slider
      # starts, or what its sum makes of that.
      def resting(reaction) = along(reaction.curve, Values.start(reaction.slider))

      # The value of by(:osc, +address+): the first number OSC sends to the
      # address, from 0 to 1, or with +range+ (in: 0..127) from that range
      # to 0 to 1 (DESIGN.md section 17).
      def osc(address, range = nil)
        text = osc_address(address, :by)
        return new(source: "osc", args: [text]) if range.nil?

        new(source: "osc", args: [text, *osc_range(range, text)])
      end

      # The value of on_osc(+address+): 1 each time OSC sends to it, back
      # to 0 in half a second.
      def osc_hit(address) = new(source: "osc_hit", args: [osc_address(address, :on_osc)])

      # The value of on_midi(+what+, cc:, note:, channel:): 1 each time a pad
      # or key is hit (or a button's CC goes up past the middle), back to 0 in
      # half a second; with +toggle+, each hit switches it between 0 and 1.
      # on_midi(:clock) is the beat of a MIDI clock, for bpm alone.
      def midi_hit(what, toggle, midi)
        switch = Reactions.toggle(toggle)
        name = Midi.hit(what, switch && Midi.clock?(what) ? { **midi, toggle: } : midi)
        new(source: name == "clock" ? "midi_clock" : switch ? "midi_toggle" : "midi_hit", args: [name])
      end

      # +address+ as an OSC address (OSC_ADDRESS; a frozen UTF-8 String), or
      # a teaching error for +word+ (:by or :on_osc, which listen; :sending or
      # :send_osc, which send): :osc_needs_address for none to listen to,
      # :bad_osc_address for anything else (a Symbol too: the address is
      # text, and the error shows it in quotes).
      def osc_address(address, word)
        if address.nil? && %i[by on_osc].include?(word)
          raise Messages.error(ArgumentError, :osc_needs_address, word: word == :on_osc ? "on_osc" : "by(:osc)",
                                                                  example: osc_example(nil, word))
        end
        if address.is_a?(String) && address.ascii_only? && OSC_ADDRESS.match?(address)
          return -String.new(address, encoding: Encoding::UTF_8) # a frozen copy: the sketch may change its own
        end

        raise Messages.error(ArgumentError, :bad_osc_address, got: Check.shown(address), example: osc_example(address, word))
      end

      # A slider named +name+ (see SLIDER_NAME), remembered in the order the
      # sliders are made (Values.sliders), with its +start+ when it has one:
      # a number from 0 to 1, or :bad_start.
      def slider(name, start = nil)
        raise Messages.error(ArgumentError, :slider_needs_name, got: name.inspect) if name.nil?

        text = slider_name(name)
        raise Messages.error(ArgumentError, :bad_slider_name, got: Check.shown(name)) unless text

        no_start!(:slider, name, start) unless Check.number?(start) && start.between?(0, 1)
        new(source: "slider", args: [Values.add_slider(text, start&.to_f)])
      end

      # The value of on_beat(+from+).
      def beat(from) = new(source: "beat", args: [Reactions.beat_source(from)])

      # The value of when_pressed(+key+, toggle: +toggle+): it needs its key.
      def pressed(key, toggle)
        switch = Reactions.toggle(toggle)
        raise Messages.error(ArgumentError, :value_needs_key) if key.nil?

        new(source: switch ? "toggle" : "key", args: [Reactions.key(key)])
      end

      # +name+ as a slider's name (a frozen UTF-8 String), or nil when it
      # breaks the rule: a Symbol or String (:size and "size" are one
      # slider; big and small letters differ) of SLIDER_NAME, 1 to
      # LONGEST_NAME characters long as a browser counts them.
      def slider_name(name)
        return nil unless name.is_a?(Symbol) || name.is_a?(String)

        text = utf8(name.to_s)
        return nil unless text&.match?(SLIDER_NAME) && Canvas.length(text) <= LONGEST_NAME

        -text
      end

      private

      # The ends of the in: of by(:osc, +address+, in: +range+): a Range of
      # two numbers (Integer or Float), finite (as a browser's numbers
      # too), with an end at each side, the two not the same. 0...127 is
      # read as 0..127 (only the ends count), and 127..0 turns the other
      # way. Else :bad_osc_range.
      def osc_range(range, address)
        ends = range.is_a?(Range) ? [range.begin, range.end].map { Beats.plain(_1) } : []
        ok = ends.size == 2 && ends.all? { (_1.is_a?(Integer) || _1.is_a?(Float)) && _1.to_f.finite? } &&
             ends[0].to_f != ends[1].to_f
        return ends if ok

        raise Messages.error(ArgumentError, :bad_osc_range, got: Check.shown(range),
                                                            example: "by(:osc, #{address.inspect}, in: 0..127)")
      end

      # A line that would work for +word+ (see osc_address): +address+ when
      # a / in front makes it an address (:bass is by(:osc, "/bass")), else
      # a made-up one.
      def osc_example(address, word)
        text = address.to_s if address.is_a?(String) || address.is_a?(Symbol)
        text = nil unless text&.ascii_only?
        text = "/#{text}" if text && !text.start_with?("/")
        text = nil unless text && OSC_ADDRESS.match?(text)
        case word
        when :on_osc then "on_osc(#{(text || "/kick").inspect})"
        when :sending then "sending(#{(text || "/step").inspect})"
        when :send_osc then "send_osc #{(text || "/cutoff").inspect}, by(:slider, :cutoff)"
        else "by(:osc, #{(text || "/bass").inspect})"
        end
      end

      # An in: (+range+) on a by that is not :osc teaches where it belongs
      # (:in_only_osc), showing the by as it was written.
      def no_range!(thing, what, range, **more)
        raise Messages.error(ArgumentError, :in_only_osc, got: written(thing, what, **more, in: range)) unless range.nil?
      end

      # A +start+ on a by that makes no slider, or one no slider has.
      def no_start!(thing, what, start, **more)
        raise Messages.error(ArgumentError, :bad_start, got: written(thing, what, **more, start:)) unless start.nil?
      end

      # by(...) as it was written: +thing+, +what+ and the keywords given.
      def written(thing, what, **more)
        shown = [thing, what].compact.map { Sums.shown(_1) } + more.compact.map { |name, given| "#{name}: #{Sums.shown(given)}" }
        "by(#{shown.join(", ")})"
      end

      # +text+ in UTF-8, or nil when it is not valid text.
      def utf8(text)
        out = if text.encoding == Encoding::UTF_8 then text
              elsif text.ascii_only? || text.encoding == Encoding::BINARY then text.dup.force_encoding(Encoding::UTF_8)
              else text.encode(Encoding::UTF_8)
              end
        out.valid_encoding? ? out : nil
      rescue EncodingError
        nil
      end
    end
  end

  # Sums with a value: 10 + low * 40 (DESIGN.md section 18, "Ruby の形").
  # Value's operators make them here; here they are worked out, checked and
  # written down as code.
  module Sums
    # Where a sum is worked out as it is written, and where a word given a
    # value draws its pictures: what the value follows at 0, 1/60 ... 1, the
    # 61 places of a reaction to a value (Reaction::VALUES).
    PLACES = Array.new(61) { _1 / 60.0 }.freeze
    # The most steps of one sum. Nobody writes a longer one, but a loop that
    # uses its own answer twice (x = x * x) doubles it every time round.
    MOST_STEPS = 1_000
    # How tightly the parts of a sum hold together, for the parentheses: one
    # that holds less than what it stands in needs them. A name or a number: 5.
    HOLDS = { :+ => 1, :- => 1, :* => 2, :/ => 2, :-@ => 3, :** => 4 }.freeze

    # The words that compare a value or ask what number it is now, which
    # Ruby can't know (max, min and sort ask with <=>).
    COMPARING = %i[< <= > >= <=>].freeze
    ASKING = %i[between? % modulo remainder div divmod round floor ceil truncate to_i to_f to_r integer? finite? infinite?
                nan? zero? nonzero? positive? negative? even? odd? step times].freeze

    # The number on the left of a sum with a value (10 + low): what a value
    # gives Ruby when it asks (Value#coerce).
    class Left
      def initialize(number) = @number = number

      def +(other) = Sums.of(:+, @number, other)
      def -(other) = Sums.of(:-, @number, other)
      def *(other) = Sums.of(:*, @number, other)
      def /(other) = Sums.of(:/, @number, other)
      def **(other) = Sums.of(:**, @number, other)

      (COMPARING + %i[% modulo remainder div divmod fdiv]).each do |word| # (Ruby wants a Float of 10.fdiv at once)
        define_method(word) { |*given| raise Sums.compared(@number, word, given) }
      end
    end

    module_function

    # The value of +left+ +operator+ +right+: one of them is a value, the
    # other a number, or a value that follows the same thing.
    def of(operator, left, right)
      a = operand(left)
      b = operand(right)
      value = left.is_a?(Value) ? left : right
      raise not_numbers(value, attempted(operator, left, right)) if a.nil? || b.nil?
      raise two_values(left, right, attempted(operator, left, right)) if left.is_a?(Value) && right.is_a?(Value) &&
                                                                         !left.same_source?(right)

      made(value, operator, a, b)
    end

    # The value of -value or value.abs.
    def alone(operator, value)
      raise not_numbers(value, operator == :abs ? "#{value.code}.abs" : "-#{value.code}") if value.color?

      made(value, operator, value)
    end

    # The value of value.clamp(*limits): two numbers, the smaller one first,
    # or a range of them. nil is no limit there.
    def clamp(value, limits)
      ends = limits.size == 1 && limits.first.is_a?(Range) ? [limits.first.begin, limits.first.end] : limits
      got = "#{shown(value, 5)}.clamp(#{limits.map { shown(_1) }.join(", ")})"
      raise not_numbers(value, got) if value.color?

      numbers = ends.compact
      unless ends.size == 2 && !numbers.empty? && numbers.all? { Check.number?(_1) } && numbers.sort == numbers
        raise Messages.error(ArgumentError, :value_clamp, value: value.bare.code, got:)
      end

      made(value, :clamp, value, *ends.map { _1 && operand(_1) })
    end

    # +value+ with +operator+ done to +parts+ (values that follow what it
    # does, numbers, nil for no limit), checked at every place.
    def made(value, operator, *parts)
      steps = 1 + parts.sum { _1.is_a?(Value) ? _1.steps : 0 }
      if steps > MOST_STEPS
        raise Messages.error(ArgumentError, :value_too_long, value: value.bare.code, most: Check.commas(MOST_STEPS))
      end

      sum = [operator, *parts.map { _1.is_a?(Value) ? _1.sum || :v : _1 }].freeze
      a, b, c = parts.map { _1.is_a?(Value) ? _1.numbers : _1 }
      numbers = at_once(operator, a, b) || Array.new(PLACES.size) do |i|
        x = a.is_a?(Array) ? a[i] : a
        y = b.is_a?(Array) ? b[i] : b
        z = c.is_a?(Array) ? c[i] : c
        number = work(operator, x, y, z)
        raise no_number(value, sum, i, divided_by_zero?(operator, x, y)) unless fine?(number)

        number
      end
      Value.made(value, sum, numbers.freeze, steps)
    end

    # The numbers of the sums an animate block makes over and over, numbers
    # +a+ and a number +b+ or the other way round, as work makes them, five
    # times as fast. nil for any other, and when one of them may be too big.
    def at_once(operator, a, b)
      if a.is_a?(Array) && b.is_a?(Numeric)
        b = b.to_f
        out = case operator
              when :+ then a.map { _1 + b + 0.0 }
              when :- then a.map { _1 - b + 0.0 }
              when :* then a.map { _1 * b + 0.0 }
              end
      elsif a.is_a?(Numeric) && b.is_a?(Array)
        a = a.to_f
        out = case operator
              when :+ then b.map { a + _1 + 0.0 }
              when :- then b.map { a - _1 + 0.0 }
              when :* then b.map { a * _1 + 0.0 }
              end
      end
      out if out&.sum&.finite?
    end

    # +operator+ worked out: always a Float (never -0.0, which would be
    # written as -0), a colour for :hsl, or a Complex number for the square
    # root of a number below 0.
    def work(operator, x, y = nil, z = nil)
      case operator
      when :+ then x + y.to_f + 0.0
      when :- then x - y.to_f + 0.0
      when :* then x * y.to_f + 0.0
      when :/ then x / y.to_f + 0.0
      when :** then x.to_f**y + 0.0
      when :-@ then 0.0 - x
      when :abs then x.abs
      when :clamp then x.clamp(y, z).to_f + 0.0
      when :hsl then Color.hsl(x, y, z)
      else raise ArgumentError, "a value's sum has no #{operator.inspect}"
      end
    end

    # Is +number+ one a picture can use (or a colour)?
    def fine?(number) = number.is_a?(String) || Check.plain?(number)

    # Does +operator+ divide +x+ by 0 here? (0 ** -1 is 1 / 0 too.)
    def divided_by_zero?(operator, x, y) = operator == :/ ? y.zero? : operator == :** && x.zero? && y.negative?

    # The number of +value+ when what it follows is at +v+, anywhere from 0
    # to 1. Between two places it may be none (1 / (low - 0.51)): then it is
    # that of the nearest place.
    def at(value, v)
      place = (v * (PLACES.size - 1)).round
      return value.numbers[place] if v == PLACES[place] # (worked out already)

      number = within(value.sum, v.to_f)
      fine?(number) ? number : value.numbers[(v * (PLACES.size - 1)).round.clamp(0, PLACES.size - 1)]
    end

    # +part+ of a sum worked out with +v+ (a Float) for the value.
    def within(part, v)
      return part == :v ? v : part unless part.is_a?(Array)

      operator, x, y, z = part
      work(operator, within(x, v), within(y, v), within(z, v))
    end

    # [+value+ without the numbers that are only added to it, those added up]:
    # t * 90 + low * 60 is low * 60 and t * 90.
    def apart(value)
      part = value.sum
      still = 0.0
      while part.is_a?(Array) && %i[+ -].include?(part.first)
        operator, x, y = part
        if y.is_a?(Numeric)
          still += operator == :+ ? y : -y
          part = x
        elsif x.is_a?(Numeric)
          still += x
          part = operator == :+ ? y : [:-@, y]
        else break
        end
      end
      return [value, still] if part.equal?(value.sum)

      [Value.new(source: value.source, args: value.args, sum: (part unless part == :v)), still]
    end

    # The numbers of +sum+ done with +value+, for a value made with its sum
    # written down (Value.new). Sums.made has them at once.
    def numbers(value, sum)
      PLACES.each_with_index.map do |v, i|
        number = within(sum, v)
        fine?(number) ? number : raise(no_number(value, sum, i, false))
      end.freeze
    end

    # +sum+ as a value keeps it: frozen, all the way in.
    def kept(sum) = sum.is_a?(Array) ? sum.map { kept(_1) }.freeze : sum

    # How often +sum+ works something out.
    def steps(sum) = sum.is_a?(Array) ? 1 + sum.sum { steps(_1) } : 0

    # A number, or a value that is one, as a sum takes it (Ruby's kinds of
    # number besides Integer and Float as a Float), or nil for anything else.
    def operand(thing)
      return thing.color? ? nil : thing if thing.is_a?(Value)
      return thing if Check.plain?(thing)

      thing.to_f if Check.number?(thing)
    end

    # --- as code ----------------------------------------------------------------

    # +sum+ as Ruby code, with +name+ for the value (which holds together as
    # tightly as +holds+), and only the parentheses it needs.
    def written(sum, name, holds) = text(sum, name, holds).first

    # [the code of +part+ of a sum, how tightly it holds together (HOLDS)].
    def text(part, name, holds)
      return [name, holds] if part == :v
      return [part.inspect, part&.negative? ? HOLDS[:-@] : 5] unless part.is_a?(Array)

      operator, *parts = part
      first, *rest = parts.map { text(_1, name, holds) }
      tight = HOLDS[operator]
      case operator
      when :hsl then ["hsl(#{[first, *rest].map(&:first).join(", ")})", 5]
      when :abs then ["#{held(first, 5)}.abs", 5]
      when :clamp then ["#{held(first, 5)}.clamp(#{rest.map(&:first).join(", ")})", 5]
      when :-@ then ["-#{held(first, tight + 0.5)}", tight]
      when :** then ["#{held(first, tight + 0.5)} ** #{held(rest.first, HOLDS[:-@])}", tight] # 2 ** -low, 2 ** low ** 3
      else ["#{held(first, tight)} #{operator} #{held(rest.first, tight + 0.5)}", tight] # a - (b - c)
      end
    end

    # A part (as text answers it) where it must hold as tightly as +least+.
    def held(part, least) = part.last < least ? "(#{part.first})" : part.first

    # +thing+ as a message shows it: a value as its code, a picture by its
    # kind only (all of it may be long), anything else as Ruby shows it.
    def shown(thing, least = 0)
      return held(text(thing.sum || :v, thing.bare.code, 5), least) if thing.is_a?(Value)

      short(thing.is_a?(Node) ? "#<#{thing.class}>" : thing.inspect)
    end

    # +left+ +operator+ +right+ as it was written, when no sum came of it.
    def attempted(operator, left, right)
      tight = HOLDS[operator] || 0.5
      short("#{shown(left, tight)} #{operator} #{shown(right, tight + 0.5)}")
    end

    # +text+, cut where it gets too long to read.
    def short(text) = text.size > 120 ? "#{text[0, 117]}..." : text

    # A number as a message shows it: 0, 0.5, 0.017, -10.
    def tidy(number)
      near = number.abs < 1 ? format("%.2g", number).to_f : number.round(2)
      near == near.round && near.abs < 1e15 ? near.round : near
    end

    # --- the teaching errors ------------------------------------------------------

    def not_numbers(value, got) = Messages.error(TypeError, :value_math, value: value.bare.code, got:)

    def two_values(one, other, got)
      Messages.error(ArgumentError, :two_values, one: one.bare.code, other: other.bare.code, got:)
    end

    # +sum+ done with +value+ is no number at +place+ (one of PLACES).
    def no_number(value, sum, place, by_zero)
      code = value.bare.code
      Messages.error(by_zero ? ZeroDivisionError : ArgumentError, by_zero ? :value_by_zero : :value_no_number,
                     value: code, v: tidy(PLACES[place]), got: short(written(sum, code, 5)))
    end

    # +left+ was asked +word+ (with +given+), and one of them is a value.
    def compared(left, word, given)
      value = [left, *given].grep(Value).first
      got = if word.match?(/\w/)
              "#{shown(left, 5)}.#{word}#{"(#{given.map { shown(_1) }.join(", ")})" unless given.empty?}"
            else attempted(word, left, given.first)
            end
      Messages.error(TypeError, :value_compared, value: value.bare.code, follow: value.bare.follow, got: short(got))
    end
  end

  class Value
    (Sums::COMPARING + Sums::ASKING).each do |word|
      define_method(word) { |*given| raise Sums.compared(self, word, given) }
    end
  end

  # --- a value where a picture word takes a number --------------------------------

  class Value
    # How deep in Arrays the numbers of a word can lie: path([[0, 0], [low, 5]])
    # has them in the points of a list among what it was given. An Array that
    # has itself in it is never followed further round.
    DEEP = 3

    class << self
      # Is there a value among +things+, or in an Array there (as in the
      # points of path)? A word asks when it was given something that is no
      # plain number.
      def any?(*things) = among?(things)

      def among?(things, deep = DEEP)
        things.any? { |thing| thing.is_a?(Value) || (deep.positive? && thing.is_a?(Array) && among?(thing, deep - 1)) }
      end

      # Is +thing+ a value that is a number (not a colour, hsl(low * 360))?
      def number?(thing) = thing.is_a?(Value) && !thing.color?

      # +thing+ where what the values follow is at +v+: a value is its number
      # (or colour) there, and an Array has each of its things so.
      def now(thing, v, deep = DEEP)
        return thing.at(v) if thing.is_a?(Value)

        thing.is_a?(Array) && deep.positive? ? thing.map { now(_1, v, deep - 1) } : thing
      end

      # The value that +things+ follow, what +word+ was given: one alone
      # (without its sum), or a teaching error, as one word can follow one.
      def followed(word, things)
        found = nil
        each_in(things) do |value|
          next found = value if found.nil? || found.same_source?(value)

          raise Messages.error(ArgumentError, :two_values_in_word, word:, one: found.bare.code, other: value.bare.code)
        end
        found.bare
      end

      # Every value among +things+, also those in Arrays there.
      def each_in(things, deep = DEEP, &block)
        things.each do |thing|
          next yield(thing) if thing.is_a?(Value)

          each_in(thing, deep - 1, &block) if deep.positive? && thing.is_a?(Array)
        end
      end

      # hsl with a value among its numbers: a colour that changes.
      def hsl(*numbers)
        value = followed(:hsl, numbers)
        %i[hue saturation lightness].zip(numbers) do |name, n|
          Check.number(n, word: :hsl, name:, example: "hsl(200, 70, 50)") unless number?(n)
        end
        Sums.made(value, :hsl, *numbers)
      end

      # What +receiver+ becomes by +word+ when a value is among what the
      # word was given: a ValuePart, or a motion with one in it. Without a
      # receiver (nil) the word is a shape's. The words call it with all they
      # take, so the same writing is the same part.
      def part(receiver, word, *args, **options)
        step = ValuePart::Step.new(word:, args: kept(args), options: kept(options))
        return ValuePart.of(step.value, nil, step) if receiver.nil?

        Values.tried(step)
        Asobi.change(receiver) { |art| ValuePart.on(art, step) }
      end

      # move, which may follow a value each way: a move for each value, the
      # plain numbers along with the first. The value the picture follows
      # already is the first, so both are one part.
      def moved(receiver, **ways)
        still, following = ways.partition { |_, n| !n.is_a?(Value) }.map(&:to_h)
        own = followed_by(receiver)
        moves = following.group_by { |_, n| n.bare }.sort_by.with_index { |(value, _), i| own == value ? -1 : i }
        moves.each_with_index.reduce(receiver) do |art, ((_, some), i)|
          part(art, :move, **ways.to_h { |name, _| [name, 0] }, **(i.zero? ? still : {}), **some.to_h)
        end
      end

      # +art+ as one part, when it is a part with moves and looks around it:
      # they go into its pictures. Else nil.
      def whole(art)
        case art
        when ValuePart then art
        when Transformed then whole(art.art)&.also(ValuePart::Placed.new(matrix: art.matrix))
        when Styled then whole(art.art)&.also(ValuePart::Looked.new(style: art.style))
        end
      end

      # +art+ as a part whose pictures are groups (dots.in_ring(40 + low * 40),
      # also moved or glowing), which takes the words of a group. Else nil.
      def group(art)
        part = whole(art)
        part if part&.group?
      end

      # The pictures of a group whose places follow a value (group), each a
      # part, as a group. Else nil.
      def many(art) = group(art)&.many

      # +item+ of a one_by_one group as the word gets it, on its own with the
      # middle of its box (or another +anchor+) at the origin, and what puts
      # the answer back where it was: for a part whose middle moves with its
      # value. nil for any other (a part around one middle too), whose box
      # has the middle.
      def alone(item, anchor = :center)
        return unless (part = whole(item))
        home = ValuePart::Homed.new(anchor:)
        # (a part with one that follows another value in it is never steady: at home once is enough)
        return if part.motion.steady?(anchor) || part.motion.step == home

        back = ValuePart::Follow.new(part:, anchor:, way: 1)
        [ValuePart.unplaced(part).first.also(home), # (the same one wherever it stands)
         ->(node, room = nil) { ValuePart.at_home(node, item) || ValuePart.of(part.value, node, back).fit(room) }]
      end

      # +art+ changed by +matrix+ around its own +anchor+ (a name): for a part
      # whose anchor moves with its value (the foot of a bar around the
      # origin that grows), each of its pictures around its own. nil for any
      # other, which has the point its box has; so has one that gets its size
      # from two values (a table of the places of one for each of the other's).
      def around(art, matrix, anchor)
        return if matrix.identity?

        if art.is_a?(Transformed) && (inside = ValuePart.before(matrix, art.matrix))
          turned = around(art.art, inside, anchor)
          return turned && Asobi.transform(turned, art.matrix)
        end
        part = whole(art)
        return if part.nil? || part.motion.steady?(anchor, matrix)

        step = part.motion.step
        return ValuePart.of(part.value, Anchor.around(part.motion.base, matrix, anchor), step) if ValuePart.moving?(step)

        part.also(ValuePart::Around.new(matrix:, anchor:)) unless part.motion.inner
      end

      # +art+ as a row or a ring takes it. That puts a part by its room, so
      # what turned or grew each of its pictures around a point of its own
      # (around) does it around that of the room: the pictures stay together
      # in the place they get.
      def by_room(art)
        case art
        when Transformed
          inside = by_room(art.art)
          inside.equal?(art.art) ? art : Asobi.transform(inside, art.matrix)
        when Styled
          inside = by_room(art.art)
          inside.equal?(art.art) ? art : Styled.made(inside, art.style)
        when ValuePart
          base, step = art.motion.base, art.motion.step
          inside = by_room(base)
          return Asobi.transform(inside, Anchor.apply(step.matrix, inside, step.anchor)) if step.is_a?(ValuePart::Around)

          inside.equal?(base) ? art : ValuePart.of(art.value, inside, step)
        else art
        end
      end

      # +part+ with its +anchor+ at the origin wherever that is, to be changed
      # there and put back (alone).
      def held(part, anchor) = part.also(ValuePart::Follow.new(part:, anchor:, way: -1))

      private

      # The value that the pictures of +art+ follow, when it is one part.
      def followed_by(art)
        art = art.art while art.is_a?(Transformed) || art.is_a?(Styled)
        art.value if art.is_a?(ValuePart)
      end

      # What a word was given, as its part keeps it: the sketch may change
      # its own Arrays and Strings later.
      def kept(thing, deep = DEEP)
        case thing
        when Array then deep.positive? ? thing.map { kept(_1, deep - 1) }.freeze : thing
        when Hash then thing.transform_values { kept(_1) }.freeze
        when String then -thing
        else thing
        end
      end
    end

    # A value is no picture: circle + low, show low.
    def to_art
      example = color? ? "star.colored(#{code})" : "circle(10 + #{bare.code} * 40)"
      raise Messages.error(TypeError, :value_not_picture, got: code, example:)
    end
  end

  # The picture of a word that was given a value where it takes a number:
  # circle(10 + low * 40), star.move(right: x * 50) (DESIGN.md section 18).
  #
  # It is another picture for every place of the value from 0 to 1, and each
  # is made by the word itself, given the numbers of that place. So where
  # low is 0.5, circle(10 + low * 40) is exactly circle(30). It plays as a
  # reaction to a value always did (flower.pulse.by(low)): its pictures are
  # drawn ahead, at 61 places, and the browser shows the one where the value
  # is now, its numbers between those of two places. No Ruby runs while it
  # plays, and the browser never sees a sum.
  #
  # A word written after it does to the part what it would do to each of its
  # pictures. Moves, turns and sizes stay around the part, so its copies
  # (repeat, in_ring ...) are one part; so do the looks of a part that is a
  # shape. Every other word goes in, as one more step of its pictures. A word
  # that follows the same value goes in too; one that follows another value
  # is a part around this part. Only a colour or a line goes in deeper, past
  # the words that move a picture, put an effect around it or let it show
  # through, to what those were given (looked, on): it is in the reel once so,
  # and not again for every place of their value.
  class ValuePart < Reaction
    include Clock::Ticking # (the words of art.rb ask it as they ask a clock part, and Clock.of makes it one last)

    # The most pictures of one part, however far it turns (as Clock.count_for).
    MOST_PLACES = 3_600
    # What a word is tried on (Values.tried).
    ONE = Many.made([Circle.new(1.0)].freeze)
    # Words that take any number: one place says whether they take the value.
    LIMITLESS = %i[move rotate scale colored in_row in_column in_grid in_fan].freeze

    # A word with what it was given: values, and all else it takes.
    Step = Data.define(:word, :args, :options) do
      # The value it follows, without a sum.
      attr_reader :value

      def initialize(word:, args:, options:)
        @value = Value.followed(word, [args, options.values])
        super
      end

      # A changed one is made as a new one is, so it knows its value, too
      # (Ruby 3.2's own with leaves initialize out).
      def with(**changes) = self.class.new(**to_h, **changes)

      # What the word makes of +picture+ (nil: the word is a shape's) where
      # the value is at +v+. (Around a named point of what follows another
      # value it goes as ValuePart.on has it: around that of its room. A clock
      # part takes no word by itself: a scale(1 + low) leaves it bare at 0.)
      def call(picture, v)
        return around(picture).call(picture, v) if named? && picture && ValuePart.in?(picture)

        held = picture && Clock.worded(picture)
        made = (held || Asobi).public_send(word, *args.map { Value.now(_1, v) }, **options.transform_values { Value.now(_1, v) })
        held.equal?(picture) ? made : made.art
      end

      # Does it put the same around whatever picture it is given (a move, a
      # turn around the origin or another point)? Then parts of many pictures
      # share their frames (Clock::Builder#held_frames).
      def wraps?
        case word
        when :move, :opacity, :glowing, :blurred, :shadowed then true
        when :rotate, :scale
          point = options.fetch(word == :rotate ? :around : :from, :origin)
          point == :origin || (point.is_a?(Array) && point.none?(Value))
        else false
        end
      end

      # Is it a turn or a size around a named point of the picture?
      def named?
        return false unless word == :rotate || word == :scale

        point = options.fetch(word == :rotate ? :around : :from, :origin)
        !point.is_a?(Array) && point.to_s != "origin"
      end

      # That, around the place of that point on +art+.
      def around(art)
        name = word == :rotate ? :around : :from
        with(options: { **options, name => Anchor.point(art, Anchor.check(options[name], word:, name:, example: nil)).freeze }.freeze)
      end

      # Does it do the same to a picture wherever that is?
      def anywhere? = named? || (word != :rotate && word != :scale && (wraps? || look? || word == :colored))

      # call, for the line the word is written on: what it can't take there
      # is said of the value (explained).
      def tried(picture, v)
        call(picture, v)
      rescue ArgumentError, TypeError => e
        raise explained(e, v)
      end

      # Is it a look that a picture is painted with? (Not a gradient: that is
      # a sheet as big as what it is put on.)
      def look?
        return word == :outlined || word == :stroke unless word == :colored

        options.keys == [:all] && args.none?(Gradient)
      end
      alias_method :even?, :look?
      def solid? = true

      # Is one colour all in it that follows the value?
      def hue? = look? && args.grep(Value).size == 1 && !options[:width].is_a?(Value)

      # Those colours at +moments+ (CSS).
      def hues(moments) = moments.map { Color.css(args.grep(Value).first.at(_1)) }

      # What the word makes of +picture+ with the colour of a shift_color
      # around it for the one that follows the value.
      def shifted(picture)
        colors = args.map { _1.is_a?(Value) ? Clock::SHIFT : Color.css(_1) }
        return Clock.paint(picture, colors, options[:all], nil) if word == :colored

        line = { stroke: colors.first, stroke_width: options[:width].to_f }
        Asobi.put_style(picture, (word == :outlined ? { fill: "none", **line } : line).freeze)
      end

      # Is the +look+ (a step) the same on the pictures it makes as on what it
      # makes them of? Yes when it only moves that, wraps it in an effect or
      # says how much shows through.
      def outside?(look) = wraps? && (word != :opacity || look.solid?)

      # A turn or a move by a sum is two: rotate(t * 90 + low * 60) is
      # rotate(low * 60) and rotate(t * 90), one after the other or the other
      # way round. [the one that is the same at every place of the value (a
      # matrix), the word without it], or nil when there is none. A turn around
      # the :bottom needs to know of what: +art+, which the word was given.
      def apart(art = nil)
        if word == :move
          ways = options.transform_values { _1.is_a?(Value) ? Sums.apart(_1) : [0, _1] }
          rest = ways.transform_values(&:first).freeze
          still = ways.transform_values(&:last)
          return [Affine.translate(still[:right] - still[:left], still[:down] - still[:up]), with(options: rest)] if rest != options
        elsif word == :rotate && (wraps? || (art && !options[:around].is_a?(Array)))
          turning, still = Sums.apart(args.first)
          return if turning.equal?(args.first)

          around = Anchor.check(options.fetch(:around, :origin), word:, name: :around, example: nil)
          [Anchor.apply(Affine.rotate(still), art, around), with(args: [turning].freeze)]
        end
      end

      # Does it leave the room of every picture as it is?
      def flat? = word == :opacity || (word == :colored && !(options[:all] && args.size > 1))

      # The places, of +moments+, where the pictures of a base take all the
      # room they ever take: for a line, where it is widest.
      def widest(moments) = line? ? [moments.max_by { Value.now(options[:width], _1) }] : moments
      def line? = word == :outlined || word == :stroke

      # Does its line get wider and thinner with the value?
      def swells? = line? && options[:width].is_a?(Value)

      # The effect it puts around a picture (or :opacity), nil for any other.
      def effect = { opacity: :opacity, glowing: :glow, blurred: :blur, shadowed: :shadow }[word]

      # +node+ (which may move) without what the word takes the place of: the
      # same effect, or its own opacity.
      def over(node) = effect.nil? || Clock.free?(node, effect) ? node : Without.new(key: effect).call(node, 0.0)

      # How wide its line gets.
      def width = line? ? Array.new(Reaction::VALUES) { Value.now(options[:width], _1 / (Reaction::VALUES - 1.0)) }.max : 0.0

      # How many pictures show it well: 61, or for a turn as many as it takes
      # that it is never more than 6 degrees from one to the next.
      def places
        turn = args.first
        count = Reaction::VALUES
        return count unless word == :rotate && turn.is_a?(Value)

        count = count * 2 - 1 until count * 2 - 1 > MOST_PLACES || smooth?(turn, count)
        count
      end

      private

      # Are the +count+ angles of +turn+ close enough to each other?
      def smooth?(turn, count)
        Array.new(count) { turn.at(_1 / (count - 1.0)) }.each_cons(2).all? { |one, other| (one - other).abs <= 6.0001 }
      end

      # The error the word raised at +v+, about the value it was given there:
      # out of the range the word takes, or a number for a colour. Any other
      # mistake is as it always was, and shows the value as it is written.
      def explained(error, v)
        key, said = Messages.about(error)
        shown, given, first = said && culprit(said[:got], v)
        return error unless given

        if %i[need_at_least need_between].include?(key) || (key == :bad_area && given.at(v).negative?)
          name = said[:name] || :over
          return Messages.error(error.class, :value_out_of_range, value: given.bare.code, v: Sums.tidy(v), word:, name:,
                                                                  got: Sums.tidy(given.at(v)),
                                                                  example: within_limits(given, first ? nil : name, said))
        end
        return Messages.error(TypeError, :value_not_color, word:, got: given.code, value: given.bare.code) if key == :bad_color

        Messages.error(error.class, key, **said, got: shown)
      end

      # What the word complains about at +v+, as it is written: a value, or an
      # Array with one in it (a point); then that value, and whether it stands
      # first in the word. Or nil.
      def culprit(got, v)
        [args, options.values].each_with_index do |things, named|
          things.each_with_index do |thing, i|
            [thing, *(thing if thing.is_a?(Array))].each do |part|
              values = []
              Value.each_in([part]) { values << _1 }
              next unless values.any? && Value.now(part, v).inspect == got

              return [Check.shown(part), values.min_by { _1.color? ? 0 : _1.at(v) }, named.zero? && i.zero?]
            end
          end
        end
        nil
      end

      # The word again with +given+ kept within the limits it takes, as a
      # line that runs: circle((low * 40 - 10).clamp(0, 30)).
      def within_limits(given, name, said)
        least = said[:min] || 0
        most = said[:max] ? said[:max].to_s.delete(",").to_i : Sums.tidy(given.numbers.max)
        most = least + 10 unless most > least
        kept = "#{Sums.held(Sums.text(given.sum || :v, given.bare.code, 5), 5)}.clamp(#{least}, #{most})"
        name = nil if word == :image && name == :size # (it has a name, and is the second)
        "#{written_so_far}#{"#{name}: " if name}#{kept})"
      end

      # The word up to where the value goes.
      def written_so_far
        case word
        when :image then "image(\"cat.jpg\", "
        when :text then "text(\"ruby\", "
        else Shapes::WORDS.include?(word) ? "#{word}(" : "circle.#{word}("
        end
      end
    end

    # The other steps: what a word written after a part does to each of its
    # pictures. +call+ answers the picture changed; the same change is ==.

    # A change of colours, lines or opacity (Asobi.restyle). Two blocks that
    # do the same to three looks are the same change.
    class Edit
      LOOKS = [{}, { fill: "none", stroke: "asobi:line", stroke_width: 2.0 },
               { fill: "asobi:fill", stroke: "asobi:line", stroke_width: 2.0, opacity: 0.5 }].each(&:freeze).freeze

      attr_reader :does

      def initialize(edit)
        @edit = edit
        @does = LOOKS.map { edit.call(_1) }.freeze
      end

      def call(picture, _v) = Asobi.restyle(picture, &@edit)
      def flat? = LOOKS.zip(does).all? { |was, is| line(was) == line(is) } # (as Step#flat?: the line stays as wide)
      def line(style) = Style.stroked?(style) ? Style.stroke_width(style) : 0.0
      def even? = true
      def solid? = LOOKS.zip(does).all? { |was, is| was[:opacity] == is[:opacity] }
      def ==(other) = other.is_a?(Edit) && does == other.does
      alias eql? ==
      def hash = does.hash
    end

    Paint = Data.define(:colors, :all) do
      def call(picture, _v) = all ? Asobi.paint_all(picture, colors) : Asobi.paint(picture, colors)
      def flat? = !(all && colors.size > 1)
      def even? = colors.none?(Gradient)
      def solid? = true
    end
    Clear = Data.define(:color) do
      def call(picture, _v) = Asobi.clear_paint(picture, color)
      def flat? = true
      def even? = true
      def solid? = true
    end
    Affect = Data.define(:key, :value) do
      # (the same effect in a clock part is taken off, as Clock::Live does)
      def call(picture, _v) = Asobi.affect(Clock.strip(picture, key), key, value)
      def flat? = key == :blend
      def outside?(_look) = true

      # The room of pictures that have +room+ without it.
      def spread(room) = Effects.grow(room, { key => value }, IDENTITY)

      # Does it only come on top of what +picture+ has?
      def on_top?(picture) = key != :clip && Clock.free?(picture, key)
    end
    Without = Data.define(:key) do # an effect, or :opacity
      def call(picture, _v) = key == :opacity ? Clock.strip_opacity(picture) : Clock.strip(picture, key)
    end
    Placed = Data.define(:matrix) do
      def call(picture, _v) = Asobi.transform(picture, matrix)
      def outside?(_look) = true
    end

    # A look that was put around a part (on a shape, or effects), as it is
    # on one picture: a group takes its effects itself.
    Looked = Data.define(:style) do
      def call(picture, _v)
        return Styled.made(picture, style) unless picture.is_a?(Many) && Style.effects_only?(style)

        style[:effects].reduce(picture) { |art, (key, value)| Affect.new(key:, value:).call(art, 0.0) }
      end
    end

    # Flush with a side of the part's +room+ (Text.flush): a bar in a row
    # that is lined up by its :bottom grows up from there.
    Flush = Data.define(:x, :y, :room) do
      def call(picture, _v)
        picture = Text.flush(picture, x:, y:)
        box = room && picture.box(IDENTITY)
        return picture unless box

        right = x == :left ? room.x0 - box.x0 : (x == :right ? room.x1 - box.x1 : 0.0)
        down = y == :top ? room.y0 - box.y0 : (y == :bottom ? room.y1 - box.y1 : 0.0)
        right.zero? && down.zero? ? picture : Asobi.transform(picture, Affine.translate(right, down))
      end
    end

    # One picture of its groups. +style+: in the look of the group, as that
    # changes with the value too (else it stays around the split group).
    Pick = Data.define(:index, :style) do
      def call(picture, _v)
        inside = picture
        inside = inside.art while inside.is_a?(Styled) || inside.is_a?(Transformed)
        inside.many if inside.is_a?(Clock::Held) # (none to pick from a group held in a look: Unexpressible)
        raise Clock::Unexpressible if inside.is_a?(Clock::HoleArt) && Clock.many?(inside)

        group = ValuePart.group_in(picture)
        item = group.items[index]
        style && !group.style.empty? ? Styled.new(item, group.style) : item
      end
    end

    # A table with a gap that follows a value (Convert.lay_out). +lists+: is
    # each row a list of cells, or a picture that is a row of its own?
    Table = Data.define(:lists, :aligns, :gap, :align) do
      def call(picture, v)
        rows = picture.items.each_with_index.map { |row, i| lists[i] ? row.items : row }
        Convert.lay_out(rows, aligns, gap.at(v), align)
      end
    end

    # The parts of a motion in its pictures as they are at this moment
    # (Room.resolve), for the picture of one moment.
    Resolve = Data.define do
      def call(picture, _v) = Room.resolve(picture)
      def flat? = Clock.building? # (a clock part has the room of the motion it is of)
    end

    # The +anchor+ of each picture's own box (:center, :bottom ...) at the
    # origin (Value.alone).
    Homed = Data.define(:anchor) do
      def call(picture, _v)
        x, y = Anchor.point(picture, anchor)
        Asobi.transform(picture, Affine.translate(-x, -y))
      end

      # The room of a picture that has the box +box+ without the step, and
      # whether that is as exact as measuring it (Strip#boxes).
      def moved(box, _v)
        x, y = Anchor.point(Motion::Spot.new(box), anchor)
        box.moved(-x, -y)
      end
      def upright? = true
    end

    # A move by where the +anchor+ of +part+'s picture is (+way+: 1), or as
    # far the other way (-1): what is around the origin to that point, and back.
    Follow = Data.define(:part, :anchor, :way) do
      def call(picture, v)
        x, y = part.motion.point(anchor, v)
        Asobi.transform(picture, Affine.translate(x * way, y * way))
      end

      def moved(box, v)
        x, y = part.motion.point(anchor, v)
        box.moved(x * way, y * way)
      end
      def upright? = true
    end

    # A turn or a size around the +anchor+ of each picture (Value.around).
    Around = Data.define(:matrix, :anchor) do
      def call(picture, _v) = Anchor.around(picture, matrix, anchor)
      def outside?(look) = look.flat? # (a line would move the point)

      def moved(box, _v) = Clock.room_box(box, Anchor.apply(matrix, Motion::Spot.new(box), anchor))
      def upright? = matrix.b.zero? && matrix.c.zero?
    end

    SAME = [Placed, Resolve, Follow].freeze # as Step#wraps?
    STILL = [Edit, Paint, Clear, Affect, Without, Placed, Looked, Resolve].freeze # the same at every place of the value

    # The pictures of a part, as a motion of one second: at 0 the picture
    # where the value is 0, at the end the one where it is 1.
    #
    #   value    what it follows, without a sum
    #   base     what its word was given: a picture, or nil for a shape
    #   step     the word (a Step, or one of the others)
    #   chained  is the base a part that follows the same value? Then the
    #            word gets the picture of that part where the value is now,
    #            and the two are one part of the reel
    class Strip < Motion
      PLAN = Plan::Frames.new(kind: :value, every: 1.0, source: nil, stagger: nil, step: nil, effect: nil)
      KEPT = 100_000 # the most pictures in the groups it keeps (keep)

      attr_reader :value, :base, :step, :chained

      # A shape's pictures are all made here, once, and measured while they
      # are at hand, so a number that is out of range somewhere is said on
      # the very line it is written on (Value.part tries the other words).
      def initialize(value, base, step)
        @value = value
        @base = base
        @step = step
        @chained = base.is_a?(ValuePart) && base.value.same_source?(value)
        setup(1.0, method(:picture), nil, PLAN, 0)
        @room = measure { step.tried(nil, _1) } if base.nil?
      end

      # The picture where the value is at +v+ (0 to 1).
      def picture(v)
        return make(v) unless @kept

        @kept[v] || make(v).tap { @kept[v] = _1 if @kept.size < @most }
      end

      # Keep its pictures from here on, groups of +size+: every picture of
      # the group is a part of its own (ValuePart#many) and asks for them.
      def keep(size)
        @kept ||= {}
        @most = KEPT / [size, 1].max
      end

      # Its pictures as a group of parts, made by the block the first time
      # (ValuePart#many).
      def group_of = @group_of ||= yield

      # The one where it is 0. What kind of picture it is (a shape, a group,
      # what look it has) is the same at every place. A big one is made
      # again when it is asked for: a run may have thousands of parts.
      def sample = @sample || picture(0.0).tap { @sample = _1 if small?(_1) }

      # How many times thicker a line around it gets in it (Style.thickest):
      # at one of the ends.
      def widest = @widest ||= [sample, picture(1.0)].compact.map { Style.thickest(_1) }.max || 1.0

      # Is each of its pictures a shape and nothing more?
      def bare? = defined?(@bare) ? @bare : (@bare = base.nil? && sample.is_a?(Bare))

      # Are its pictures groups, or parts whose pictures are (dots.scale(1 +
      # low).rotate(x * 90))?
      def group? = defined?(@group) ? @group : (@group = group(sample))

      # How many pictures the reel has of it.
      def places = @places ||= [chained ? base.motion.places : Reaction::VALUES, step.is_a?(Step) ? step.places : 0].max

      # [what the first word of the part was given, the steps from there on].
      def chain
        return [base, [step]] unless chained

        root, steps = base.motion.chain
        [root, steps << step]
      end

      # Where any of its pictures is (Motion#room).
      def room(_range = nil) = defined?(@room) ? @room : (@room = room_of(step, base))
      alias_method :measured, :room

      def fit(room) = @room = room

      # Where the +anchor+ of its picture is, where the value is at +v+.
      def point(anchor, v)
        i = (v * (places - 1)).round
        Anchor.point(i / (places - 1.0) == v ? Spot.new(boxes[i]) : picture(v), anchor)
      end

      # Is the +anchor+ of every one of its pictures where that of its room is?
      # With a +matrix+: as far as that asks (a height grows from the bottom,
      # however far to the right that is).
      def steady?(anchor, matrix = nil)
        across, along = still(anchor)
        (across || (matrix && matrix.a == 1 && matrix.b.zero?)) && (along || (matrix && matrix.c.zero? && matrix.d == 1))
      end

      # [does it stay there across?, and up and down?]
      def still(anchor)
        (@still ||= {})[anchor] ||= begin
          at = Anchor.point(Spot.new(room), anchor)
          points = boxes.compact.map { Anchor.point(Spot.new(_1), anchor) }
          inside = inner ? inner.motion.still(anchor) : [true, true]
          [0, 1].map { |i| inside[i] && points.all? { |point| (point[i] - at[i]).abs < 1e-6 } }
        end
      end

      # The part that follows another value in its pictures, if they are one.
      def inner = defined?(@inner) ? @inner : (@inner = Value.whole(sample))

      # The box of each of its pictures, for the words that go around a point
      # of them: every frame of a block asks. A step that only moves or
      # stretches them says it from those of the base.
      def boxes
        @boxes ||= if chained && step.respond_to?(:moved) && step.upright?
                     base.motion.boxes.zip(moments).map { |box, v| box && step.moved(box, v) }
                   else
                     Memo.during { moments.map { |v| Memo.turn.then { picture(v).box(IDENTITY) } } }
                   end
      end

      # The first and the last of the boxes when the others are on the straight
      # way from one to the other (a bar that gets higher), or nil. Turned or
      # stretched around a point of theirs, they are so still: the room is that
      # of these two, for each frame of a block that does so.
      def ends
        return @ends if defined?(@ends)

        sides = boxes.map { |box| box && box.words.nil? && [box.x0, box.y0, box.x1, box.y1] }
        way = sides.first.zip(sides.last).map { |from, to| to - from } if sides.all?
        far = way&.max_by(&:abs)
        straight = way && sides.all? do |side|
          went = far.zero? ? 0.0 : (side[way.index(far)] - sides.first[way.index(far)]) / far
          went.between?(0.0, 1.0) && way.each_with_index.all? { |w, i| (sides.first[i] + w * went - side[i]).abs < 1e-9 }
        end
        @ends = (boxes.values_at(0, -1) if straight)
      end

      # How far they get from the middle of the room: exactly for shapes that
      # are quick to measure so, else to its corners (Motion#room_reach).
      def room_reach(_range = nil)
        return nil unless room
        return @reach if defined?(@reach)

        middle = Affine.translate(-room.cx, -room.cy)
        far = Memo.during { moments.filter_map { Room.reach(picture(_1), middle) }.max } if plain?(sample)
        @reach = Motion.capped_reach(far, room)
      end

      # The places of the value its pictures are for.
      def moments = Array.new(places) { _1 / (places - 1.0) }

      private

      def group(art)
        case art
        when Many then true
        when Transformed, Styled then group(art.art)
        when ValuePart then art.group?
        when Room then art.art.is_a?(Many) || Clock.many?(art.art)
        # (What a Room had in it: Resolve.)
        when Clock::Ticking then Clock.many?(art)
        else false
        end
      end

      def make(v) = step.call(chained ? base.motion.picture(v) : base, v)

      # The room +step+ gives +base+. A look goes into the parts in a picture,
      # and makes others of them at every place: measured picture by picture,
      # the parts of three values around one another would be 61 x 61 x 61. So
      # it is worked out from the room of the base where a step does the same
      # to every picture there.
      def room_of(step, base)
        return base.box(IDENTITY) if step.respond_to?(:flat?) && step.flat?
        return step.spread(base.box(IDENTITY)) if step.is_a?(Affect) && step.on_top?(base)
        # (turned, a box is as big as its corners sweep: a shape that is quick to measure is measured)
        if chained && step.respond_to?(:moved) && (step.upright? || !plain?(sample))
          return Box.union(base.motion.ends.map { step.moved(_1, 0.0) }) if step.is_a?(Around) && base.motion.ends

          return Box.union(base.motion.boxes.zip(moments).filter_map { |box, v| box && step.moved(box, v) })
        end

        if step.is_a?(Edit) && (under = base.motion).step.respond_to?(:flat?) && under.step.flat? # (a line, on colours)
          return step.call(under.base, 0.0).box(IDENTITY)
        end
        measure(chained || !step.is_a?(Step) ? moments : step.widest(moments)) { picture(_1) }
      end

      # Every picture is measured, and let go.
      def measure(places = moments)
        Memo.during do
          Box.union(places.map do |v|
            Memo.turn
            made = yield(v)
            if v.zero?
              @bare = base.nil? && made.is_a?(Bare)
              @sample ||= made if small?(made)
            end
            made.box(IDENTITY)
          end)
        end
      end

      # Little enough to be kept with the part?
      def small?(art)
        art = art.art while art.is_a?(Transformed) || art.is_a?(Styled)
        !(art.is_a?(Path) && art.commands.size > 64) && !(art.is_a?(Many) && art.size > 64)
      end

      def plain?(art)
        case art
        when Circle, Ellipse, Rect, Space, Image, Text then true
        when Path then art.commands.size <= 64 && art.commands.none? { _1.first == :cubic }
        when Transformed then plain?(art.art)
        when Styled then Style.plain?(art.style) && plain?(art.art)
        else false
        end
      end
    end

    class << self
      # The part of +step+ on +base+ (nil: a shape), which follows +value+.
      # The same step on the same picture, after the same value, is the same
      # part (Values.part). (A look says nothing of a value: a Paint may go
      # with the size of a picture, or with the colour somebody gave it.)
      def of(value, base, step)
        inner = Value.whole(base) unless base.nil?
        base = inner if inner&.value&.same_source?(value)
        Values.part(base, step.is_a?(Step) ? step : [value, step]) { new(motion: Strip.new(value, base, step)) }
      end

      # What +step+ (a word with a value) makes of +art+, which may be a part
      # already. The reel says each shape's look in full: a part around all of
      # a picture would have everything in it again for each of 61 colours. So
      # a look goes in as far as it can, to what is painted.
      # A turn or a size around a named point of what follows another value
      # goes around that point of its room (as Value.around has it).
      def on(art, step)
        step = step.around(art) if step.named? && (part = Value.whole(art)) && !part.value.same_source?(step.value)
        (step.look? && into(art, step)) || of(step.value, art, step)
      end

      # +art+ with the look +step+ in it; nil for a clock part, which takes no
      # words (the Room it is in does). Only the frames of an animate block
      # take one (+deep+), when a line gets wider with the value: each frame
      # gets it then, where the frames would be there again for every width.
      def into(art, step, deep = step.swells?)
        case art
        when Transformed
          inside = into(art.art, step, deep)
          inside && Transformed.new(inside, art.matrix)
        when Room
          inside = into(art.art, step, deep) unless step.swells? && moves_as_one?(art)
          inside ? art.valued(inside, step) : of(step.value, art, step)
        when ValuePart
          base = art.motion.base
          mine = art.motion.step
          framed = deep && framed?(base)
          around = mine.is_a?(Around) && art.motion.chained # (a point of what follows the value: nothing comes between)
          if !around && mine.respond_to?(:outside?) && mine.outside?(step) && (framed || !art.value.same_source?(step.value))
            inside = into(base, step, deep)
            return of(art.value, inside, mine) if inside
          end
          return relined(base, mine, step) if mine.is_a?(Step) && mine.line? && step.line?
          return into(into(base, mine, true), step, true) if framed && mine.is_a?(Step) && mine.look?

          of(step.value, art, step)
        when Clock::Frames
          Clock.each_frame(art, measure: true, same: [:value, step]) { on(Clock.worded(_1), step) } if deep && framed?(art)
        when Clock::Word then Clock.reroom(art.with(child: into(art.child, step, true))) if deep && framed?(art)
        when Clock::Ticking then nil
        else
          return of(step.value, art, step) unless art.is_a?(Styled) && Style.effects_only?(art.style)

          inside = into(art.art, step, deep)
          inside && Styled.made(inside, art.style)
        end
      end

      # Does a motion word move what is in +room+ as one? The reel has a line by
      # a value around that word (a clock part takes none), so where it stands
      # in a row, and its named points, are by the line at each place of the
      # value. (What fades is made of frames there, and so is what a block of
      # yours moves, with the line in the pictures.)
      def moves_as_one?(room)
        part = room.part
        return false unless part.is_a?(Motion) && part.plan.is_a?(Motion::Plan::Word) && !part.plan.stagger

        inside = part.plan.source
        inside = inside.plan.source while inside.is_a?(Motion) && inside.plan.is_a?(Motion::Plan::Word)
        return false if inside.is_a?(Motion) && inside.plan.is_a?(Motion::Plan::Frames)

        art = room.art
        art = art.art while art.is_a?(Transformed)
        !art.is_a?(Clock::Ticking) && !Clock::SEE_THROUGH.include?(part.plan.is.to_s)
      end

      # The line of +step+ takes the place of the one +before+ it on +art+
      # (which left no fill, if that was outlined).
      def relined(art, before, step) = on(art, before.word == :outlined ? step.with(word: :outlined) : step)

      # Is +art+ the frames of an animate block, with words around them?
      def framed?(art)
        case art
        when Clock::Frames then art.child.nil?
        when Clock::Word then framed?(art.child)
        when Room, Transformed then framed?(art.art)
        when Styled then Style.effects_only?(art.style) && framed?(art.art)
        when ValuePart then framed?(art.motion.base)
        else false
        end
      end

      # +node+, what a word or a block made of +item+ on its own with its
      # middle at the origin (Value.alone), made of +item+ where that is: the
      # same picture when nothing in it went around the origin, and then the
      # part has no way there and back to follow. nil when something did.
      # +from+: +node+ was made of that instead, where it is; +same+: which
      # is where +item+ is, so what goes around the origin does the same.
      def at_home(node, item, from = nil, same: false)
        return item if from && node.equal?(from)

        case node
        when Transformed then anywhere(Placed.new(matrix: node.matrix), at_home(node.art, item, from, same:), same)
        when Styled then (inside = at_home(node.art, item, from, same:)) && Styled.made(inside, node.style)
        when ValuePart
          step = node.motion.step
          step.is_a?(Homed) ? item : anywhere(step, at_home(node.motion.base, item, from, same:), same)
        end
      end

      # +node+, what a block made of +item+, as if it had got +part+ (which
      # shows the same) instead; nil when that cannot be told.
      def instead(node, item, part)
        return at_home(node, part, item, same: true) unless item.is_a?(Transformed) && item.matrix.translation?

        made = at_home(node, part, item.art) # (moved once too often)
        made && Asobi.transform(made, Affine.translate(-item.matrix.e, -item.matrix.f))
      end

      # [+part+ without the plain moves around it, those as one matrix]: the
      # same part for all the bars of a row, each at its place.
      def unplaced(part)
        base, step = part.motion.base, part.motion.step
        plain = step.is_a?(Placed) && step.matrix == Affine.translate(step.matrix.e, step.matrix.f)
        return [part, IDENTITY] unless part.motion.chained && (plain || moving?(step))

        inside, place = unplaced(base)
        return [inside, place * step.matrix] if plain

        [inside.equal?(base) ? part : ValuePart.of(part.value, inside, step), place]
      end

      # Is +art+ a part, with moves and looks around it?
      def in?(art)
        art = art.art while art.is_a?(Transformed) || art.is_a?(Styled)
        art.is_a?(ValuePart)
      end

      # Does +step+ only move a picture?
      def moving?(step) = step.is_a?(Follow) || (step.is_a?(Step) && step.word == :move)

      # Is the last word of a value on +art+ a move (circle.move(up: low * 30))?
      # What turns or grows it around a point of its own goes under that, and
      # may not say so then (Around). (Not of what a second value moves too:
      # its room is told better from its pictures.)
      def carried?(art)
        art = art.art while art.is_a?(Transformed)
        art.is_a?(ValuePart) && moving?(art.motion.step) && !Clock.valued?(art.motion.chain.first)
      end

      # The group a +picture+ of a part is. One that a clock part moves (what a
      # Room had in it: Resolve) is one still when each of its pictures can be
      # moved so on its own. The size of a group that follows another value goes
      # around its pictures: they are the same parts then at every place.
      def group_in(picture)
        inside = picture
        inside = inside.art while inside.is_a?(Transformed)
        if inside.is_a?(Clock::Word)
          items, style = Clock.split(picture)
          return items ? Many.new(items, style) : raise(Clock::Unexpressible)
        end
        return Many.of(picture) unless picture.is_a?(Transformed) && in?(inside) && picture.matrix.b.zero? && picture.matrix.c.zero?

        group = group_in(picture.art)
        Many.new(group.items.map { Asobi.transform(_1, picture.matrix) }, Style.transform(group.style, picture.matrix))
      end

      # The matrix that does before +matrix+ what +turn+ (around a point of the
      # picture) does after it, when that stretches the picture upright, so the
      # points of its box are where they were: grown and then turned around the
      # top is turned and then grown, and the first is the same part in every
      # frame. nil for any other.
      def before(turn, matrix)
        return unless matrix.b.zero? && matrix.c.zero? && matrix.a.positive? && matrix.d.positive?

        Affine.new(turn.a, turn.b * matrix.a / matrix.d, turn.c * matrix.d / matrix.a, turn.d, 0.0, 0.0)
      end

      # The point that a block's answer +node+ goes around (Around), the first
      # when there are more, or nil.
      def anchor_in(node)
        case node
        when Transformed, Styled then anchor_in(node.art)
        when ValuePart then anchor_in(node.motion.base) || (node.motion.step.anchor if node.motion.step.is_a?(Around))
        end
      end

      # What +step+ makes of +art+, when it does that wherever +art+ is (or
      # +here+: where it is).
      def anywhere(step, art, here = false)
        return if art.nil?

        case step
        when Step then of(step.value, art, step) if here || step.anywhere?
        when Around then Anchor.around(art, step.matrix, step.anchor)
        when Placed then step.call(art, 0.0) if here || step.matrix.translation?
        else step.call(art, 0.0) if STILL.include?(step.class)
        end
      end

      # Does +step+ do the same to a picture wherever that is? (Most of these
      # paint it.)
      def painting?(step)
        return step.look? if step.is_a?(Step)
        return true if step.is_a?(Resolve)

        (step.is_a?(Edit) || step.is_a?(Paint) || step.is_a?(Clear)) && step.even?
      end

      # A table with a gap that follows a value: [bars, lines].to_art(gap:
      # low * 40) (Convert.lay_out). What is laid out is one picture, as the
      # rows and their cells have to move together.
      def table(rows, aligns, gap, align)
        lists = rows.map { _1.is_a?(Array) }.freeze
        cells = Many.new(rows.map { _1.is_a?(Array) ? Many.new(_1) : _1 })
        of(gap.bare, cells, Table.new(lists:, aligns: aligns.dup.freeze, gap:, align:))
      end
    end

    def initialize(motion:) = super(motion:, turn: "value", **motion.value.reaction)

    # What it follows, without a sum.
    def value = motion.value

    # The part of a moving part (a Room), whose own room is +room+: the box of
    # all the moving part takes, where each place of the value puts it, has
    # more in it (the highest bar where the lowest one's foot is).
    def fit(room)
      motion.fit(room) if room && motion.base.is_a?(Room)
      self
    end

    # One more step for each of its pictures.
    def also(step) = ValuePart.of(value, self, step)

    def inspect = "#<Asobi::ValuePart #{value.code}>"
    alias_method :to_s, :inspect
    def pretty_print(q) = q.text(inspect)

    # Is each of its pictures a shape and nothing more? Then a look goes
    # around the part as around a shape.
    def bare? = motion.bare?

    # Are its pictures groups?
    def group? = motion.group?

    # The part with the moving parts in its pictures as they are now, for
    # the picture of one moment (Room.resolve). A line that was left around a
    # group that moves as one (ValuePart.moves_as_one?) goes into its pictures.
    def resolved
      return self if Room.resolve(motion.sample).equal?(motion.sample)

      base = motion.base
      step = motion.step
      return ValuePart.on(Room.resolve(base), step) if base.is_a?(Room) && step.is_a?(Step) && step.swells? && ValuePart.moves_as_one?(base)

      of_now || also(Resolve.new)
    end

    # A moving group that follows a value, with more of the same value around it
    # (ring.fade(2).scale(1 + low), the ring of low too): as one part, with the
    # words after the motion on the group as it is now. Else each of its 61
    # pictures would have a part of 61 in it, which are always at the same
    # place. nil for any other, and where a word needs the room of the motion.
    def of_now
      room, steps = motion.chain
      return unless room.is_a?(Room) && group?

      now = Room.resolve(room)
      return unless Value.whole(now)&.value&.same_source?(value)

      steps.each_with_index.reduce(now) do |art, (step, i)|
        next (ValuePart::STILL.include?(step.class) ? Value.whole(art).also(step) : (return)) unless step.is_a?(Step)

        step = step.around(room) if i.zero? && step.named?
        return unless step.wraps? || step.look?

        ValuePart.of(value, art, step)
      end
    end

    # --- the building blocks of art.rb --------------------------------------

    def restyled(&edit) = bare? ? Styled.made(self, Style.clean(edit.call(Style::NONE))) : looked(Edit.new(edit))

    def painted(colors, all, _seen = nil)
      return Styled.made(self, { fill: colors.first }.freeze) if bare? && !colors.first.is_a?(Gradient)

      looked(Paint.new(colors:, all:))
    end

    def cleared(color, _seen = nil)
      Asobi.clear_paint(motion.sample, color).equal?(motion.sample) ? self : looked(Clear.new(color:))
    end

    # The part with another +look+ (an Edit, Paint or Clear). Its pictures
    # are the same whether they get it or what the word was given does, when
    # the word only moves that, or puts an effect around it: then that gets
    # it, once, and not each of the pictures.
    def looked(look)
      step = motion.step
      return also(look) unless look.even? && step.respond_to?(:outside?) && step.outside?(look)

      ValuePart.of(value, look.call(motion.base, 0.0), step)
    end

    def affected(key, value)
      return Styled.made(self, Style.affect(Style::NONE, key, value)) if bare?

      rest = stripped(key)
      rest.is_a?(ValuePart) ? rest.also(Affect.new(key:, value:)) : Asobi.affect(rest, key, value)
    end

    # Without the effect +key+ (or its own :opacity). As a look (looked), that
    # is taken off what the word was given, once, when it is there.
    def stripped(key)
      return self if Clock.free?(motion.sample, key)

      without = Without.new(key:)
      step = motion.step
      return also(without) unless step.is_a?(Step) && (step.wraps? || step.look?)

      rest = without.call(motion.base, 0.0)
      step.effect == key ? rest : ValuePart.of(value, rest, step)
    end

    # Lined up by a side, its pictures keep to that side of its room; by the
    # middle, they are as they were before.
    def flushed(x: nil, y: nil)
      part = motion.step.is_a?(Flush) ? motion.base : self
      return part.also(Flush.new(x:, y:, room: part.box(IDENTITY))) unless [x, y].all? { _1.nil? || _1 == :center }

      Text.flush(part.motion.sample, x:, y:).equal?(part.motion.sample) ? part : part.also(Flush.new(x:, y:, room: nil))
    end

    # --- the words of Asobi::Many -------------------------------------------
    # On a part whose pictures are groups, arranging arranges each of them,
    # and any other word works on the group's pictures one by one, each a part
    # of its own.

    Art::ARRANGING.each do |word|
      define_method(word) do |*args, **options, &block|
        next super(*args, **options, &block) unless group?
        next many.change_each(&block) if word == :change_each

        options[:seed] ||= Asobi::Random.next_seed if word == :scattered
        next Value.part(self, word, *args, **options) if Value.any?(*args, *options.values)

        arranged = also(Arrange.new(word:, args: Motion.own(args), options: options.transform_values { Motion.own(_1) }.freeze))
        arranged.tap { _1.motion.sample } # (what is wrong with it is said now)
      end
    end

    # An arranging word without a value.
    Arrange = Data.define(:word, :args, :options) do
      def call(picture, _v) = Many.of(picture, !%i[in_fan change_each].include?(word)).public_send(word, *args, **options)
    end

    # (one picture of a group comes without the group's look, as many[0] does)
    (Node::PICKING + %i[[] slice]).each do |word|
      define_method(word) do |*args, &block|
        picked = (group? ? many : Many.new([self])).public_send(word, *args, &block)
        step = picked.motion.step if picked.is_a?(ValuePart)
        step.is_a?(Pick) ? also(Pick.new(index: step.index, style: false)) : picked
      end
    end

    # Its groups' pictures, each a part: a group of parts. (Made once: every
    # word of a group asks, and so does each picture of a part around it.)
    def many = motion.group_of { grouped }

    def method_missing(name, ...)
      return super unless Many.method_defined?(name) && group?

      many.public_send(name, ...)
    end

    def respond_to_missing?(name, all = false) = (Many.method_defined?(name) && group?) || super

    private

    def grouped
      group = ValuePart.group_in(motion.sample)
      motion.keep(group.size)
      changing = motion.moments.any? { ValuePart.group_in(motion.picture(_1)).style != group.style }
      items = Array.new(group.size) { also(Pick.new(index: _1, style: changing)) }
      Many.made(items.freeze, changing ? Style::NONE : group.style)
    end
  end

  module Clock
    # What the words of a part get where the reel has a hole (+art+): what
    # they put around it is drawn around the picture in it. +part+ is that
    # picture, a moving part (as in a Live) or any other, which is measured
    # as it is. A word that would do more (paint what is in the picture,
    # arrange its pictures) is Unexpressible.
    class Held < Live
      def self.of(node) = new(part: node, art: node)
      def painted(colors, all) = colors.any?(Gradient) ? raise(Unexpressible) : super

      def many(_by_room = false)
        inside = art
        inside = inside.art while inside.is_a?(Transformed) || inside.is_a?(Styled)
        Clock.many?(inside) ? raise(Unexpressible) : Many.new([self])
      end

      private

      def outside(k, m)
        return super if k.positive? || part.is_a?(Motion) || part.is_a?(Room::Piece)

        # (a line is wider around what gets bigger in it, as in the box of a group)
        widen.positive? ? Style.around([part], { stroke: "line", stroke_width: widen * 2 }, m) : part.box(m)
      end
    end

    # The hole of what a word with a value was given. A word goes around it
    # also when there are frames in it (an animate block's) and it could go
    # around every one of them: else the reel had all of them again for each
    # place of the value. (Asked for each place, so it looks once.)
    class ValueHole < HoleArt
      def dressed = once(:look) { pictures.uniq { Clock.target_style(_1) } }
      def stripped(key) = once(key) { children.all? { Clock.free?(_1, key) } } ? self : raise(Unexpressible)

      # (Text.flush: only words change.)
      def flushed(x:, y:)
        once([x, y]) { pictures.all? { Text.flush(_1, x:, y:).equal?(_1) } } ? self : raise(Unexpressible)
      end

      private

      def once(what)
        known = (Clock.note(:known)[self] ||= {})
        known.fetch(what) { known[what] = yield }
      end

      def pictures = children.flat_map { met(_1) }

      # What it is that gets another look in +node+: of frames, each picture.
      def met(node)
        case node
        when Transformed then met(node.art)
        when Styled then Style.effects_only?(node.style) ? met(node.art) : [node]
        when Frames then Clock.drawn(node).flat_map { met(_1) }
        when HoleArt then node.children.flat_map { met(_1) }
        when Word then SEE_THROUGH.include?(node.is) ? [node] : met(node.child)
        when Later then met(node.child)
        when React then Clock.d1?(node) ? met(node.child) : [node]
        when ValuePart then node.bare? ? [node] : met(node.motion.sample)
        else [node]
        end
      end
    end

    # The pictures of a value part, for each place of the value from 0 to 1.
    # Its room is the part's own (Strip#room), so nobody measures them. Those
    # that are kept stay to the end of the build, as they are not asked for
    # in order (Canvas::Builder#look_along).
    class Along < Film
      def initialize(places, &) = super(1.0, places, value: true, &)

      private

      def draw(i, count) = [at(*moment(i, count)), nil]
      def let_go(_k) = nil

      # (Seven places of 61 tell how wide a line gets on the way.)
      def thicken(picture, k = 0) = (super if (k % 10).zero? || k == @count - 1)
    end

    class << self
      # +node+ as a word gets it: a clock part takes none by itself.
      def worded(node) = node.is_a?(Ticking) && !node.is_a?(ValuePart) ? Held.of(node) : node

      # Every picture of the +frames+ part (in a preview the first: it shows
      # no other).
      def drawn(frames) = Array.new(Thread.current[GUESSING] ? 1 : frames.count) { frames.frame.call(_1, frames.count) }

      # Has +node+ no effect +key+ yet (or no :opacity of its own), which
      # another would take the place of?
      def free?(node, key)
        case node
        when Many then !Style.has?(node.style, key)
        when Styled then !Style.has?(node.style, key) && free?(node.art, key)
        when Transformed then free?(node.art, key)
        when Frames then drawn(node).all? { free?(_1, key) }
        when HoleArt then node.children.all? { free?(_1, key) }
        when Word then !(key == :opacity && SEE_THROUGH.include?(node.is)) && free?(node.child, key)
        when Later then free?(node.child, key)
        when React then !d1?(node) || free?(node.child, key)
        when Room then free?(node.art, key)
        when ValuePart then free?(node.motion.sample, key)
        else true
        end
      end
    end

    # The parts that follow a value (ValuePart) as Clock.of has them: a react
    # to the value around the part's pictures, as frames.
    class Builder
      # The most parts of one picture that have frames of their own to follow
      # a value: with more, each would have one frame in the reel at most
      # (Canvas::MAX_ALL_FRAMES, shared out), and stand still.
      MOST_VALUE_PARTS = 3_600

      def value_part(part)
        remembered(@values, part) do
          turn, rest = unturned(part) if Clock.framing?
          next (turn.identity? ? value_part(rest) : Transformed.new(value_part(rest), turn)) if turn

          root, steps = part.motion.chain
          shifted = root && shifting(part, root, steps)
          next shifted if shifted

          turned = Clock.framing? && around(part, root, steps)
          next turned if turned

          key = shared_key(part.value, steps) if root && Clock.framing?
          one_more(part) unless key
          frames = held_frames(part, root, steps, key) if key || held?(root)
          React.new(turn: "value", fields: fields_of(part), child: frames || whole_frames(part, root))
        end
      end

      private

      # +part+ as it is. One with a moving part in it is made now, so that a
      # step that cannot be kept fails here (Unexpressible), not later.
      def checked(part)
        value_part(part) if Clock.moving?(part.motion.chain.first)
        part
      end

      def one_more(part)
        @value_parts = (@value_parts || 0) + 1
        return if @value_parts <= MOST_VALUE_PARTS

        raise Messages.error(ArgumentError, :value_many_parts, most: Check.commas(MOST_VALUE_PARTS), value: part.value.code)
      end

      # In a frame, a part each of whose pictures turns or grows around a point
      # of its own (ValuePart::Around), as three: its pictures with that point
      # at the origin, the turn, and the way back to where the point is. Only
      # the turn is another in every frame, and all of them share the rest.
      # nil when there is none, or a word after it can't be shared.
      def around(part, root, steps)
        return unless (last = steps.rindex { _1.is_a?(ValuePart::Around) })

        turn = steps[last]
        after = steps.drop(last + 1)
        looks = after.all? { ValuePart::STILL.include?(_1.class) } ? after : []
        under = steps.take(last).reduce(root) { |art, step| ValuePart.of(part.value, art, step) }
        back = [ValuePart::Follow.new(part: under, anchor: turn.anchor, way: 1), *(after if looks.empty?)]
        return unless (key = shared_key(part.value, back))

        turned = Asobi.transform(Value.held(under, turn.anchor), turn.matrix)
        frames = held_frames(part, turned, back, key) or return
        frames = frames.with(room: roomy(frames.room))
        node = React.new(turn: "value", fields: fields_of(part), child: frames)
        looks.empty? ? node : unholed(still(looks.reduce(Held.of(node)) { |art, look| look.call(art, 0.0) }))
      rescue Unexpressible
        nil
      end

      # In your animate block a part is made anew for each frame, often of
      # another picture but by the same words: s.rotate(t * 90).move(right:
      # x * 40). When those put the same around any picture, all the parts
      # share one table of frames (Frames#key) and differ in their hole.
      def shared_key(value, steps)
        return unless steps.all? { |step| step.is_a?(ValuePart::Step) ? step.wraps? : ValuePart::SAME.any? { step.is_a?(_1) } }

        (Clock.note(:value_keys)[:all] ||= {})[[value, steps]] ||= Object.new
      end

      # A colour that follows a value on a picture that moves, in a frame, or
      # under a look that follows another value (dress): as the colour of a
      # shift_color that the value turns. What it is on is in the reel once
      # then, where frames would have it again for each of 61 colours. nil
      # when it is on none of these, when more than the colour follows the
      # value, or when a shift_color of the sketch paints it too.
      def shifting(part, root, steps)
        hue, *others = steps.grep(ValuePart::Step)
        return unless others.empty? && hue&.hue? && steps.all? { ValuePart::STILL.include?(_1.class) || _1.equal?(hue) }

        art = still(root)
        return unless Clock.framing? || Clock.moving?(art) || Clock.note(:dressed).key?(part)
        return if Clock.shift?(part.motion.sample)

        child = steps.reduce(held(root, art)) { |made, step| step.equal?(hue) ? step.shifted(made) : step.call(made, 0.0) }
        child = unholed(still(child))
        return child unless Clock.shift?(child) # (it is covered: colored(hsl(x * 360, 90, 60)).colored(:red))

        from, to, *more = hue.hues(moments = part.motion.moments)
        room = child.box(IDENTITY)
        word = Word.new(is: "shift_color", every: 1.0, delay: 0.0, peak: (moments.size - 1.0) / moments.size,
                        params: { from:, to:, more: more.freeze, ease: :linear }.freeze, child:,
                        room: room && Clock.framing? ? roomy(room) : room)
        React.new(turn: "value", fields: fields_of(part), child: word)
      rescue Unexpressible
        nil
      end

      # +room+ out to a grid of about a 16th of its size. A picture that is a
      # little different in every frame has the same one in many of them so,
      # and with it the reel has the word around it once for all of those.
      def roomy(room)
        step = 2.0**Math.log2([room.width, room.height, 1e-3].max / 16).ceil
        room.alike do |box|
          Box.new(*[box.x0, box.y0].map { ((_1 / step) + 1e-6).floor * step }, *[box.x1, box.y1].map { ((_1 / step) - 1e-6).ceil * step })
        end
      end

      # The parts in +node+ are under a look that is another one at every
      # place of a value. (What has frames is in the reel once for each look
      # it is drawn in: see Canvas::Build#frames.)
      def dress(node)
        case node
        when ValuePart then Clock.note(:dressed)[node] = true
        when Word, Later, React then dress(node.child)
        when Many then node.items.each { dress(_1) }
        when Transformed, Styled, Shared, Tiling then dress(node.art)
        end
      end

      # In a frame of your animate block, what has the time in it is another
      # part every time, with frames of its own. Where that is a turn or a
      # move, it goes around the part (or in, to what the first word was
      # given), and the rest is the same part in all the frames, or plays from
      # the same ones: [what goes around, the rest of +node+], or nil. Such are
      #
      # - a turn or a move by a sum: s.rotate(t * 90 + low * 60) (Step#apart),
      # - a look on a group that is turned (or moved, or stretched) as a whole,
      #   which has the turn in the place of each of its pictures.
      def unturned(node)
        case node
        when ValuePart
          root, steps = node.motion.chain
          last = steps.rindex { !ValuePart.painting?(_1) }
          if last.nil? then turn, root = unturned(root)
          elsif (found = apart(steps[last], (root if last.zero?))) then turn, steps[last] = found
          elsif root && (found = apart(steps.first))
            turn = IDENTITY
            still, steps[0] = found
            root = Asobi.transform(root, still) unless still.identity?
          end
          turn && [turn, steps.reduce(root) { |art, step| step.is_a?(ValuePart::Step) ? ValuePart.of(step.value, art, step) : art.also(step) }]
        when Many
          first = node
          first = first.items.first while first.is_a?(Many)
          back = undone(first.matrix) if first.is_a?(Transformed) && Style.plain?(node.style)
          back && [first.matrix, settled(Asobi.transform(node, back))]
        end
      end

      def apart(step, art = nil) = (step.apart(art) if step.is_a?(ValuePart::Step))

      # The matrix that takes +matrix+ back; nil when that is flat.
      def undone(matrix)
        a, b, c, d, e, f = matrix.to_h.values
        size = (a * d) - (b * c)
        return if size.abs < 1e-9

        Affine.new(d / size, -b / size, -c / size, a / size, ((c * f) - (d * e)) / size, ((b * e) - (a * f)) / size)
      end

      # +node+ with its places rounded: what taking a turn back leaves in the
      # last digits is another in every frame.
      def settled(node)
        case node
        when Many then Many.made(node.change_items { settled(_1) }.freeze, node.style)
        when Transformed
          matrix = Affine.new(*node.matrix.to_h.values.map { _1.round(7) + 0.0 })
          matrix.identity? ? node.art : Transformed.new(node.art, matrix)
        else node
        end
      end

      # Is it worth a hole: does it move, or are there many shapes in it that
      # would be written again for every place?
      def held?(root)
        case root
        when nil then false
        when Transformed, Styled, Shared, Tiling then held?(root.art)
        when Many then root.items.size > 1 || root.items.any? { held?(_1) }
        else Clock.moving?(root)
        end
      end

      # Frames whose hole is what the first word was given, written once and
      # drawn on its own clock: when the words only move, turn, resize or
      # wrap it. Else nil.
      def held_frames(part, root, steps, key = nil)
        child = replaced(unholed(still(root)), steps)
        dress(child) if steps.grep(ValuePart::Step).any?(&:look?)
        hole = ValueHole.new(children: [child])
        given = held(root, hole)
        film = Along.new(part.motion.places) { |v| still(steps.reduce(given) { |art, step| step.call(art, v) }) }
        film.run # all now: a step that cannot be kept fails here
        node = value_frames(part, film, child, key)
        Clock.note(:holes)[node] = hole
        node
      rescue Unexpressible
        nil
      end

      # +child+ without the effects and the opacity that one of the +steps+
      # takes the place of, unless one before that measures it (so the frames
      # of a block that glows are there once, not for each place of a value
      # that makes it glow: flower.glowing(3).animate(4) { ... }.glowing(low)).
      def replaced(child, steps)
        steps.reduce(child) do |art, step|
          next art if ValuePart::STILL.include?(step.class)
          break art unless step.is_a?(ValuePart::Step) && (step.wraps? || step.look?)

          step.over(art)
        end
      end

      # +art+ (what is drawn for +root+) as the words get it.
      def held(root, art)
        return Held.new(part: root, art:) unless root.is_a?(Room)

        Held.new(part: root.part, art:, place: root.place, widen: root.widen, ops: root.ops)
      end

      # Every picture whole.
      def whole_frames(part, root)
        film = Along.new(part.motion.places) { |v| unholed(still(part.motion.picture(v))) }
        if Clock.moving?(root)
          @unsure.each(&:run) if Clock.building? && !Clock.framing? # (nobody looks for such frames in a frame: Clock.check)
          raise Guessed if Clock.guessed?(film.call(0, film.count))

          film.run
        end
        value_frames(part, film)
      end

      def value_frames(part, film, child = nil, key = nil)
        Frames.new(every: 1.0, delay: 0.0, room: part.box(IDENTITY), child:, count: film.count, frame: film, value: :between, key:)
      end

      # +node+ with the picture itself where the hole of the frames it is made
      # in stands: a frames part draws its own child in a hole, so there is
      # none in the child (DESIGN.md section 16).
      def unholed(node)
        case node
        when HoleArt then node.children.size == 1 ? node.children.first : raise(Unexpressible)
        when Ticking then node
        else Clock.map(node) { unholed(_1) }
        end
      end
    end
  end

  # The words that make values, written without a receiver: by, on_beat,
  # when_pressed, on_osc and on_midi (see Value). With require "asobi" they
  # work everywhere, like the shape words (Asobi::TopLevel makes them private
  # methods of every object). Inside a class that includes Asobi::Art the same bare
  # words are the picture's own reaction words, as spin is its own motion
  # word (Ruby finds Art's first), and with require "asobi/pure" Object has
  # none: there, Asobi.by(...), Asobi.on_beat, Asobi.when_pressed(...),
  # Asobi.on_osc(...) and Asobi.on_midi(...) make values (D15).
  #
  # Values also keeps the names of the sliders a run of a sketch makes, in
  # the order it makes them (the code read from the top): the order the
  # sliders are shown in. With each name goes where that slider starts (its
  # start:). Like the tempo, every run starts afresh (Sketch.run and
  # Sketch.forget call reset!); a slider of the run before keeps the starts
  # of that run (Slider), so no other sketch changes a picture you have.
  module Values
    # A value that follows +source+: a slider and its name, the pointer
    # (:mouse_x, :mouse_y), or a sound (:mic, :music) and its part (:low,
    # :mid, :high, :pitch; how loud without one).
    #   knob = by(:slider, :size)    flower.pulse(to: 3).by(knob)
    # start: is where the slider starts, from 0 (the left end, as without it)
    # to 1: also what a saved .svg shows.
    #   by(:slider, :size, start: 0.5)
    # With bands: n, a sound (:mic or :music alone) split into n bands, the
    # lowest first: an Array of n values, to give to many pictures.
    #   by(:music, bands: 32).map { |band| bar.by(band) }
    # :osc follows the first number OSC sends to an address (0 to 1, or
    # with in:, from that range), 0 until one comes (DESIGN.md section 17).
    #   by(:osc, "/bass"), by(:osc, "/note", in: 0..127)
    # :midi follows a MIDI controller (DESIGN.md section 19): a knob or fader
    # (cc:, 0 until it is turned), a pad or key (note:, how hard it is held),
    # or how high the last key was. channel: is for one channel of it alone.
    #   by(:midi, cc: 21), by(:midi, note: 36), by(:midi, :pitch), by(:midi, cc: 21, channel: 2)
    # A block is a mistake (:by_no_block): no Ruby runs while it plays.
    def by(source, what = nil, toggle: nil, bands: nil, start: nil, in: nil, cc: nil, note: nil, channel: nil)
      Reactions.no_toggle(:by, toggle)
      range = binding.local_variable_get(:in)
      midi = { cc:, note:, channel: }.compact
      found = bands.nil? ? Value.by(source, what, range, start, midi) : Value.bands(source, bands, what, range, start, midi)
      return found unless block_given?

      listed = "by(:#{source}, bands: #{found.size}).map { |band| star.pulse.by(band) }" if bands
      raise Messages.error(ArgumentError, :by_no_block, example: listed || "circle(#{found.code} * 50)")
    end

    # A value that is 1 on each beat heard (:mic, or :music: the song asobi
    # plays) and back to 0 in half a second.
    #   dot.pulse(to: 2).by(on_beat)
    def on_beat(from = :mic, toggle: nil)
      Reactions.no_toggle(:on_beat, toggle)
      Value.beat(from)
    end

    # A value that is 1 when +key+ is pressed and back to 0 in half a
    # second; with toggle: true, each press switches it between 0 and 1
    # (0 at first, half a second each way).
    #   dust.fade(from: 0, to: 1).by(when_pressed("1", toggle: true))
    def when_pressed(key = nil, toggle: false) = Value.pressed(key, toggle)

    # A value that is 1 each time OSC sends to +address+ (with a number or
    # without) and back to 0 in half a second, as on_beat (DESIGN.md
    # section 17).
    #   show flower, glitch: on_osc("/kick")
    def on_osc(address = nil, toggle: nil)
      Reactions.no_toggle(:on_osc, toggle)
      Value.osc_hit(address)
    end

    # A value that is 1 each time a pad or key of a MIDI controller is hit
    # (any, without note:), or a button that sends a CC (cc:), and back to 0 in
    # half a second, as on_beat; with toggle: true, each hit switches it as
    # when_pressed's does (DESIGN.md section 19).
    #   show flower, glitch: on_midi(note: 36)
    # on_midi(:clock) is the beat of a DAW or a drum machine, for bpm:
    #   bpm on_midi(:clock)
    def on_midi(what = nil, cc: nil, note: nil, channel: nil, toggle: false)
      Value.midi_hit(what, toggle, { cc:, note:, channel: }.compact)
    end

    # Every word of this module, made private wherever it is included
    # (Asobi::TopLevel): by works bare, 5.by does not.
    WORDS = instance_methods(false).freeze

    @sliders = {} # the sliders made in this run, in the order made: name => its start (nil: none was written)
    @parts = {} # [what a word was given, the word] => its ValuePart, of this run
    @tried = {} # the words with values that were tried in this run, as keys

    RUNNING = :asobi_values_running

    # A slider's name as a value has it: a String like any other (== and in a
    # Hash too), that knows the +starts+ of the run that made it.
    class Slider < String
      attr_reader :starts

      def initialize(name, starts)
        super(name)
        @starts = starts
        freeze
      end
    end

    # The most parts, and words, that a run remembers: one more and it starts
    # afresh.
    KEPT = 4_096
    # A picture with more in it than this is remembered as this very picture,
    # not by what is in it.
    SMALL = 500

    # A big picture as part of a key (see SMALL).
    class Same
      attr_reader :thing

      def initialize(thing) = @thing = thing
      def hash = thing.object_id
      def eql?(other) = other.is_a?(Same) && thing.equal?(other.thing)
    end

    class << self
      # The names of the sliders made in this run of the sketch, in the
      # order they were made.
      def sliders = @sliders.keys

      # +names+ (the sliders a picture uses) in the order they were made.
      # A name made before this run began (kept in a variable in irb) comes
      # after them, in the order given.
      def in_order(names)
        order = sliders
        names.uniq.sort_by.with_index { |name, i| [order.index(name) || order.size, i] }
      end

      # Remember +name+ (a slider's name), and its +start+ (a Float) when one
      # was written. One slider has one start: :start_differs. (But in irb no
      # run starts afresh: there a line typed again says the new one.)
      # Answers the name as the value keeps it.
      def add_slider(name, start = nil)
        said = @sliders[name]
        if start && said && start != said && !(defined?(::IRB) || defined?(::Pry))
          raise Messages.error(ArgumentError, :start_differs, name: name.to_sym.inspect, one: Canvas.exact(said),
                                                              other: Canvas.exact(start))
        end

        @sliders[name] = start || said
        Slider.new(name, @sliders)
      end

      # Where the slider +name+ starts: 0 when nothing was said (or no name).
      # That is what was said in the run that made it. But while a sketch runs
      # and its reel is made (running), what this run said comes first: a
      # slider made once, in a file the sketch requires, is the one here.
      def start(name)
        own = name.is_a?(Slider) ? name.starts : @sliders
        (Thread.current[RUNNING] && @sliders[name]) || own[name] || 0.0
      end

      # Run the block as the work of the sketch that runs now (see start).
      def running
        outer = Thread.current[RUNNING]
        Thread.current[RUNNING] = true
        yield
      ensure
        Thread.current[RUNNING] = outer
      end

      # What the values of a reel say of the sliders +names+: also where they
      # start, unless that is 0 for all of them.
      def sliding(names)
        return {} if names.empty?

        starts = names.map { Canvas.exact(start(_1).round(5)) }
        starts.all?(0) ? { "sliders" => names } : { "sliders" => names, "starts" => starts }
      end

      # The part of +step+ on +base+ (a picture, or nil for a shape), made by
      # the block the first time in this run. Written again it is the same
      # part, so a circle(2 + low * 10) in an animate block, made for each of
      # 240 frames, is one part of the reel.
      def part(base, step)
        return yield if base.is_a?(Room) && !base.is_a?(Clock::Live) # a motion's moment: never met again
        return (Clock.note(:live_parts)[base] ||= {})[step] ||= yield if base.is_a?(Room)
        return yield unless (name = name_of(base))

        key = [*name, step].freeze
        @parts.fetch(key) do
          made = yield
          @parts.clear if @parts.size >= KEPT
          @parts[key] = made
        end
      end

      # Try +step+ at every place of its value, once a run, so that what it
      # can't take is said on the line it is written on.
      def tried(step)
        return if @tried.key?(step)

        places = ValuePart::LIMITLESS.include?(step.word) ? Sums::PLACES.first(1) : Sums::PLACES
        places.each { step.tried(ValuePart::ONE, _1) }
        @tried.clear if @tried.size >= KEPT
        @tried[step] = true
      end

      # A run of a sketch starts with no sliders (as Tempo.reset!), and no
      # parts made before.
      def reset!
        @sliders = {}
        @parts = {}
        @tried = {}
        nil
      end

      private

      # [+base+ as it is in a key]: itself when it is small, else a Same. nil
      # when it holds a part of a motion's moment.
      def name_of(base)
        return [base] if base.nil? || base.is_a?(ValuePart)

        left = SMALL
        open = [base]
        until open.empty?
          case (node = open.pop)
          when ValuePart, Reaction then left -= 1
          when Room then return nil
          when Clock::Ticking then return [Same.new(base)]
          when Many
            left = -1 if node.deep?
            left -= node.items.size
            open.concat(node.items) if left >= 0
          when Transformed, Styled, Shared, Tiling then open << node.art
          when Path then left -= node.commands.size
          else left -= 1
          end
          window = node.is_a?(Many) || node.is_a?(Styled) ? node.style[:effects]&.[](:clip) : nil
          open << window if window
          return [Same.new(base)] if left.negative?
        end
        [base]
      end
    end
  end

  # Asobi.by(...), Asobi.on_beat, Asobi.when_pressed(...), Asobi.on_osc(...),
  # Asobi.on_midi(...): values anywhere, also inside a class that includes
  # Asobi::Art and with require "asobi/pure".
  extend Values
end
