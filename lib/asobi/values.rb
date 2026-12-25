# frozen_string_literal: true

module Asobi
  # A value: a number from 0 to 1 that changes in the browser while the
  # picture plays, and never runs Ruby again (DESIGN.md section 16, D2).
  # by, on_beat, when_pressed and on_osc, written without a receiver, make
  # one (see Asobi::Values):
  #
  #   knob = by(:slider, :size)          a slider named size: 0 to 1, 0 at first
  #   by(:mouse_x), by(:mic, :low)       what flower.spin.by(:mouse_x) follows
  #   on_beat, on_beat(:music)           1 on each beat, back to 0 in half a second
  #   when_pressed("1")                  1 when the key is pressed, back to 0 in half a second
  #   when_pressed("1", toggle: true)    each press switches it between 0 and 1, smoothly
  #   by(:music, bands: 32)              32 values (a frozen Array), one for each band of the sound, the lowest first
  #   by(:osc, "/bass")                  the first number OSC sends to /bass (0.4.1, DESIGN.md section 17), 0 at first
  #   by(:osc, "/note", in: 0..127)      the same, from 0..127 to 0 to 1
  #   on_osc("/kick")                    1 each time OSC sends to /kick, back to 0 in half a second
  #
  # Written after a motion, by picks the motion's frame by the value, as
  # by(:mouse_x) does (see Motion#by), so one value can move many pictures:
  #
  #   flower.pulse(to: 3).by(knob)
  #   dot.spin.by(knob)
  #
  # In Ruby a value is only where it comes from: a small frozen Data, and
  # the same writing is the same value (==). It is not a number, so a sum
  # with it (knob + 0.1, 2 * knob) and a value where a word wants a number
  # (pulse(to: knob)) are teaching errors that show the by above.
  #
  #   source  "slider", "mouse_x", "mouse_y", "mic", "music", "beat", "key",
  #           "toggle" (a key that switches), "osc" (a number OSC sends)
  #           or "osc_hit" (OSC sending at all: on_osc)
  #   args    what the source needs: a slider's name ("size"), the part of
  #           a sound ("low", "mid", "high" or "pitch"; none for how loud),
  #           where a beat is heard ("mic" or "music"), a key ("1"); for
  #           one band of a sound (source "band"), the sound, the band and
  #           how many bands there are (["music", 3, 32]: the fourth of
  #           by(:music, bands: 32)); for OSC, the address ("/bass"), and
  #           the ends of in: when it has one (["/note", 0, 127])
  Value = Data.define(:source, :args) do
    def initialize(source:, args: []) = super(source: -source.to_s, args: args.map { _1.is_a?(String) ? -_1 : _1 }.freeze)

    # #<asobi value: slider "size">, #<asobi value: mic low>,
    # #<asobi value: osc "/note" in 0..127>, #<asobi value: on_osc "/kick">
    def inspect = "#<asobi value: #{(banded? ? shown_args : [shown_source, *shown_args]).join(" ")}>"
    alias_method :to_s, :inspect

    # How it is written: by(:slider, :size), on_beat(:music),
    # when_pressed("1", toggle: true), by(:osc, "/note", in: 0..127),
    # on_osc("/kick"). The teaching errors show it.
    def code
      name = args.first
      case source
      when "slider" then "by(:slider, #{name.to_sym.inspect})"
      when "beat" then name == "mic" ? "on_beat" : "on_beat(:#{name})"
      when "key" then "when_pressed(#{name.inspect})"
      when "toggle" then "when_pressed(#{name.inspect}, toggle: true)"
      when "band" then "by(:#{args[0]}, bands: #{args[2]})[#{args[1]}]"
      when "osc" then ranged? ? "by(:osc, #{name.inspect}, in: #{args[1]}..#{args[2]})" : "by(:osc, #{name.inspect})"
      when "osc_hit" then "on_osc(#{name.inspect})"
      else "by(#{[source, *args].map { ":#{_1}" }.join(", ")})"
      end
    end

    # The number it is when what it follows is at +v+ (0 to 1).
    def at(v) = v

    # Is it one band of a sound (an element of by(:music, bands: 32))?
    def banded? = source == "band"

    # Does it follow OSC (by(:osc, ...) or on_osc)?
    def osc? = source == "osc" || source == "osc_hit"

    # The fields of the reaction it makes after a motion (Motion#by, and
    # the react of a reel): { slider: "size" }, { beat: "mic" },
    # { key: "1" }, { key: "1", toggle: true }, or, as by(:mic, :low)
    # always made, { from: "mic", what: "low" }; one band of a sound is
    # { from: "music", band: 3, bands: 32 }; OSC is { osc: "/bass" },
    # { osc: "/note", lo: 0, hi: 127 } (in: 0..127) or, for on_osc,
    # { osc: "/kick", hit: true }.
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
      else { from: source, what: name }
      end
    end

    # No sums with values in asobi 0.4.0: each is a teaching error that
    # shows how to give the value to a motion instead.
    def +(other) = raise(Value.math(self, "+", other))
    def -(other) = raise(Value.math(self, "-", other))
    def *(other) = raise(Value.math(self, "*", other))
    def /(other) = raise(Value.math(self, "/", other))

    # 2 * knob: Ruby asks the value to make 2 into something it can
    # multiply by. It can't: the same teaching error.
    def coerce(other) = raise(Value.math(other, Value.operator(caller_locations(1, 1)&.first), self))

    private

    # Does it turn its numbers from a range of its own (in: 0..127)?
    def ranged? = source == "osc" && args.size == 3

    # The source as inspect names it: on_osc for OSC sending at all.
    def shown_source = source == "osc_hit" ? "on_osc" : source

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
    # What Value.operator answers.
    OPERATORS = %w[+ - * / % ** < <= > >= <=>].freeze

    class << self
      # The value of by(+source+, +what+): a slider and its name, the
      # pointer, a sound and its part, or OSC and its address (with
      # +range+, the in: of by(:osc, "/note", in: 0..127)), with the
      # teaching errors of Motion#by. +range+ goes with :osc alone
      # (:in_only_osc).
      def by(source, what = nil, range = nil)
        from = Reactions.value_source(source)
        return osc(what, range) if from == "osc"

        no_range!(source, what, range)
        return slider(what) if from == "slider"

        part = Reactions.sound_part(from, what)
        new(source: from, args: part ? [part] : [])
      end

      # The bands of a sound: by(+from+, bands: +n+), a frozen Array of +n+
      # values (1 to 64), the lowest sound first. Band j is the value
      # Value.new(source: "band", args: ["music", j, n]), also a mic's. +from+ must
      # be :mic or :music, with no +what+ (the part of the sound): the
      # bands are the parts. Teaching errors: :bands_need_sound, and
      # need_whole or need_between for +n+; an in: (+range+) is
      # :in_only_osc.
      def bands(from, n, what = nil, range = nil)
        source = Reactions.value_source(from)
        unless %w[mic music].include?(source) && what.nil?
          got = "by(#{[from.inspect, what&.inspect, "bands: #{n.inspect}"].compact.join(", ")})"
          raise Messages.error(ArgumentError, :bands_need_sound, got:)
        end
        no_range!(from, what, range, bands: n)

        example = "by(:music, bands: 32)"
        count = Check.whole(n, word: :by, name: :bands, example:, min: 1)
        Check.number(count, word: :by, name: :bands, example:, min: 1, max: MAX_BANDS)
        Array.new(count) { new(source: "band", args: [source, _1, count]) }.freeze
      end

      # What Motion#by follows: +thing+ itself when it is a value (alone),
      # else the value of by(+thing+, +what+) (+range+: its in:). A value
      # given whole takes no in: (it belongs inside by(:osc, ...)).
      def of(thing, what, range = nil)
        return by(thing, what, range) unless thing.is_a?(Value) && what.nil?

        no_range!(thing, what, range)
        thing
      end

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

        raise Messages.error(ArgumentError, :bad_osc_address, got: address.inspect, example: osc_example(address, word))
      end

      # A slider named +name+ (see SLIDER_NAME), remembered in the order the
      # sliders are made (Values.sliders).
      def slider(name)
        raise Messages.error(ArgumentError, :slider_needs_name, got: name.inspect) if name.nil?

        text = slider_name(name)
        raise Messages.error(ArgumentError, :bad_slider_name, got: name.inspect) unless text

        Values.add_slider(text)
        new(source: "slider", args: [text])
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

      # The teaching error for a sum with a value: +left+ +operator+ +right+
      # as the sketch wrote it, a value as its code (on_beat * by(:slider, :size)).
      def math(left, operator, right)
        sides = [left, right].map { _1.is_a?(Value) ? _1.code : _1.inspect }
        Messages.error(TypeError, :value_math, got: sides.join(operator ? " #{operator} " : ", "))
      end

      # The operator Ruby is working out when it asks a value to coerce a
      # number (2 * knob): the method that called coerce (its base_label is
      # "*"; its label "Integer#*" from Ruby 3.4 on), or nil when it is no
      # operator.
      def operator(location)
        name = location&.base_label.to_s.split("#").last
        OPERATORS.include?(name) ? name : nil
      end

      private

      # The ends of the in: of by(:osc, +address+, in: +range+): a Range of
      # two numbers (Integer or Float), finite (as a browser's numbers
      # too), with an end at each side, the two not the same. 0...127 is
      # read as 0..127 (only the ends count), and 127..0 turns the other
      # way. Else :bad_osc_range.
      def osc_range(range, address)
        ends = range.is_a?(Range) ? [range.begin, range.end] : []
        ok = ends.size == 2 && ends.all? { (_1.is_a?(Integer) || _1.is_a?(Float)) && _1.to_f.finite? } &&
             ends[0].to_f != ends[1].to_f
        return ends if ok

        raise Messages.error(ArgumentError, :bad_osc_range, got: range.inspect,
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
        return if range.nil?

        shown = [thing.is_a?(Value) ? thing.code : thing.inspect, what&.inspect,
                 *more.map { |name, given| "#{name}: #{given.inspect}" }, "in: #{range.inspect}"]
        raise Messages.error(ArgumentError, :in_only_osc, got: "by(#{shown.compact.join(", ")})")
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

  # The words that make values, written without a receiver: by, on_beat,
  # when_pressed and on_osc (see Value). With require "asobi" they work everywhere,
  # like the shape words (Asobi::TopLevel makes them private methods of
  # every object). Inside a class that includes Asobi::Art the same bare
  # words are the picture's own reaction words, as spin is its own motion
  # word (Ruby finds Art's first), and with require "asobi/pure" Object has
  # none: there, Asobi.by(...), Asobi.on_beat, Asobi.when_pressed(...)
  # and Asobi.on_osc(...) make values (D15).
  #
  # Values also keeps the names of the sliders a run of a sketch makes, in
  # the order it makes them (the code read from the top): the order the
  # sliders are shown in. Like the tempo, every run starts afresh
  # (Sketch.run and Sketch.forget call reset!).
  module Values
    # A value that follows +source+: a slider and its name, the pointer
    # (:mouse_x, :mouse_y), or a sound (:mic, :music) and its part (:low,
    # :mid, :high, :pitch; how loud without one).
    #   knob = by(:slider, :size)    flower.pulse(to: 3).by(knob)
    # With bands: n, a sound (:mic or :music alone) split into n bands, the
    # lowest first: an Array of n values, to give to many pictures.
    #   by(:music, bands: 32).map { |band| bar.by(band) }
    # :osc follows the first number OSC sends to an address (0 to 1, or
    # with in:, from that range), 0 until one comes (DESIGN.md section 17).
    #   by(:osc, "/bass"), by(:osc, "/note", in: 0..127)
    def by(source, what = nil, toggle: nil, bands: nil, in: nil)
      Reactions.no_toggle(:by, toggle)
      range = binding.local_variable_get(:in)
      return Value.bands(source, bands, what, range) unless bands.nil?

      Value.by(source, what, range)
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

    # Every word of this module, made private wherever it is included
    # (Asobi::TopLevel): by works bare, 5.by does not.
    WORDS = instance_methods(false).freeze

    @sliders = {} # the names of the sliders made in this run, as keys, in the order made

    class << self
      # The names of the sliders made in this run of the sketch, in the
      # order they were made.
      def sliders = @sliders.keys

      # +names+ (the sliders a picture uses) in the order they were made.
      # A name made before this run began (kept in a variable in irb) comes
      # after them, in the order given.
      def in_order(names) = (sliders & names) | names

      # Remember +name+ (a slider's name), unless it was made already.
      def add_slider(name)
        @sliders[name] ||= true
        nil
      end

      # A run of a sketch starts with no sliders (as Tempo.reset!).
      def reset!
        @sliders = {}
        nil
      end
    end
  end

  # Asobi.by(...), Asobi.on_beat, Asobi.when_pressed(...), Asobi.on_osc(...):
  # values anywhere, also inside a class that includes Asobi::Art and with
  # require "asobi/pure".
  extend Values
end
