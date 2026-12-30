# frozen_string_literal: true

module Asobi
  # A motion whose pages are turned by something other than the clock.
  #
  #   flower.pulse.when_clicked       a click (or tap) on it plays the motion once
  #   flower.spin.while_hovered       it loops while the pointer is over it
  #   flower.pulse.when_hovered       the pointer coming over it plays it once (0.5.0)
  #   flower.spin.when_pressed("a")   the a key plays it once (no key: any key)
  #   flower.pulse.on_beat            each beat the microphone hears plays it once
  #   flower.spin.by(:mouse_x)        the pointer, left to right, picks the frame
  #   flower.pulse.by(:mic, :low)     the strength of the low sounds picks the frame
  #   flower.pulse.by(knob)           a value picks it: knob = by(:slider, :size) (Asobi::Value)
  #   ring.flash.on_osc("/kick")      each OSC message to /kick plays it once (0.4.1)
  #   flower.pulse.by(:osc, "/bass")  the first number OSC sends to /bass picks the frame
  #   ring.flash.on_midi(note: 36)    each hit of a pad of a MIDI controller plays it once (0.6.0)
  #   flower.pulse.by(:midi, cc: 21)  its knob picks the frame
  #
  # With toggle: true, each click, press or hit switches the motion on or off
  # (D6): on, it plays round and round; off, it ends the loop it is in and
  # rests.
  #
  #   flower.spin.when_pressed("1", toggle: true)
  #   flower.spin.when_clicked(toggle: true)
  #
  # After a reaction word (not after by), sounding makes a sound each time
  # the motion starts to play:
  #
  #   dot.pulse.when_clicked.sounding(:pop)    one of the named sounds
  #   dot.pulse.when_clicked.sounding(:c4)     a note
  #
  # and sending sends an OSC message at the same moment (Asobi::Sending):
  #
  #   dot.pulse.when_clicked.sending("/note", 60)
  #
  # The answer is a picture, not a motion: from the outside it does not
  # change with the clock, so every picture word and motion word works on
  # it (dot.pulse.when_clicked.repeat(12).in_ring). Inside it keeps the
  # motion and who turns its pages. No Ruby runs while it plays: its
  # frames are drawn ahead, like every frame of a reel, and the player
  # picks one (see Asobi::Reel and DESIGN.md section 9).
  #
  # Like every picture it knows nothing about drawing. Its size (box) is
  # the room that all of its frames take together, so a layout, an effect
  # or the view never has to change while it plays.
  #
  #   motion  the motion it plays
  #   turn    "click", "hover", "key", "beat", "osc", "midi" or "value"
  #   key     for "key": the key, or nil for any key; for "value": the key
  #           whose presses it follows (by(when_pressed("1"))), or nil
  #   from    for "beat": "mic" or "music"; for "value": "mouse_x",
  #           "mouse_y", "mic" or "music" (nil for a slider, a key, a beat)
  #   what    for a sound value: "low", "mid", "high" or "pitch"
  #           (nil: how loud it is overall)
  #   sound   what it sounds each time it starts to play: one of
  #           Sounds::NAMES ("pop"), a MIDI note number (60 is c4), or nil
  #           for silence. Two reactions that sound different are two parts.
  #   slider  for "value": the name of the slider it follows ("size"), or nil
  #   toggle  true when each click, press or hit switches it on or off
  #           ("click", "key" and "midi", or "value" with a key or a pad:
  #           by(when_pressed("1", toggle: true))), else nil
  #   beat    for "value": "mic" or "music" when it follows the beat
  #           (by(on_beat)), or nil
  #   band    for "value" with from "mic" or "music": which band of the sound
  #           it follows, 0 (the lowest) up (an element of by(:music,
  #           bands: 32)), else nil
  #   bands   how many bands the sound is split into (1 to 64), with band
  #   osc     for "osc" and "value": the OSC address it follows ("/bass"),
  #           else nil (0.4.1, DESIGN.md section 17)
  #   midi    for "midi" and "value": the knob, pad or key of a MIDI
  #           controller it follows ("cc:21": Asobi::Midi), else nil (0.6.0,
  #           DESIGN.md section 19)
  #   lo, hi  for "value" with osc: the ends of its in: (in: 0..127 is 0
  #           and 127), or nil (0 to 1 as it comes)
  #   hit     for "value" with osc or midi: true when it follows OSC sending
  #           at all, or the pad being hit (by(on_osc("/kick")),
  #           by(on_midi(note: 36))), else nil
  #   sent    the OSC message it sends each time it starts to play (an
  #           Asobi::Sending), or nil (0.5.0, DESIGN.md section 18)
  #   once    for "hover": true when the pointer coming over it plays it once
  #           (when_hovered, 0.5.0), or nil: it loops while the pointer is there
  #   curve   for "value": what a sum makes of the value (by(low * 0.5)), 2
  #           to 61 numbers from 0 to 1 (Value#curve, 0.5.0), or nil
  Reaction = Picture.define(:motion, :turn, :key, :from, :what, :sound, :slider, :toggle, :beat, :band, :bands,
                            :osc, :midi, :lo, :hi, :hit, :sent, :once, :curve) do
    def initialize(motion:, turn:, key: nil, from: nil, what: nil, sound: nil, slider: nil, toggle: nil, beat: nil,
                   band: nil, bands: nil, osc: nil, midi: nil, lo: nil, hi: nil, hit: nil, sent: nil, once: nil, curve: nil) = super

    def inspect
      fields = [turn, once && "once", key, from, what, band && "band #{band} of #{bands}", beat && "beat #{beat}",
                slider && "slider #{slider.inspect}", osc && (turn == "osc" ? osc.inspect : "osc #{osc.inspect}"),
                midi && (turn == "midi" ? midi : "midi #{midi}"),
                lo && "in #{lo}..#{hi}",
                hit && "hit", curve && "curve", toggle && "toggle", sound, sent && "sending #{sent.address.inspect}"]
      "#<Asobi::Reaction #{fields.compact.join(" ")} #{motion.inspect}>"
    end
    alias_method :to_s, :inspect

    # The same reaction, with a sound each time it starts to play (a click,
    # the pointer coming over it, a key, a beat, an OSC message, a pad; a
    # switch only as it goes on). A second sounding replaces the first.
    #   dot.pulse.when_clicked.sounding(:pop)       :pop :kick :snare :hat :clap :bell
    #   ring.pulse.when_pressed("a").sounding(:c4)  a note: :c4 :cs4 :db4, or "C#4"
    def sounding(sound = nil)
      raise Messages.error(ArgumentError, :sounding_on_by, from: Reactions.followed(self)) if turn == "value"

      Reaction.new(**to_h, sound: Sounds.of(sound))
    end

    # The picture it shows at rest: its first frame, or for a value the one
    # where that starts (pictures put together are each there on their own
    # way out, or in their own loop, as the player has them).
    def rest
      return picture_at(0) unless turn == "value"

      place = Value.resting(self)
      return picture_at(place * (motion.peak || motion.every)) if motion.peak || place.zero? || Motion.targets(motion).one?

      Asobi.art(Room.resolve(motion.moment(0.0, Motion.resting(self, Motion.targets(motion)))))
    end

    # The picture of the motion at +seconds+. At the end of the loop (the
    # last frame of a value that goes the whole loop) it is the loop's end
    # (see Motion#at_end), so your own animate gets t = 1.0 there.
    def picture_at(seconds)
      return Asobi.art(motion.at_end) if seconds >= motion.every

      Asobi.art(Memo.at(motion, seconds))
    end

    # The seconds of each of its frames, and how fast to play them:
    #
    #   click, hover, key, beat,  one loop of the motion, at +fps+, by the
    #   osc, midi                 same rule as the frames of a reel
    #                             (Reel.moments)
    #   value                     VALUES frames for the values 0.0 to 1.0, and
    #                             nil for the speed (no clock plays them).
    #                             A motion that goes out and comes back is
    #                             shown only on its way out (start to farthest),
    #                             so a bigger value is farther out; any other
    #                             motion over its whole loop, both ends in.
    def moments(fps = 30)
      return Reel.moments(motion, fps) unless turn == "value"

      to = motion.peak || motion.every
      n = Asobi::Reaction::VALUES
      [Array.new(n) { |i| to * i / (n - 1.0) }, nil]
    end

    # Its frames as pictures (the first is the rest picture). While a reel
    # is built they are worked out once (see Asobi::Memo).
    def pictures(fps = 30)
      return moments(fps).first.map { picture_at(_1) } unless fps == 30

      Memo.recall(:strip, self) { moments.first.map { picture_at(_1) } }
    end

    # Its room (D11): where its motion can be over one loop, or, following
    # a value, on its way from the start to the farthest point (see
    # Motion#room). Under any transform, the room's corners are moved;
    # where they turn, no farther out than its motion reaches (see
    # Clock.room_box).
    def box(m)
      room = motion.room(room_range)
      return room if room.nil? || m.equal?(IDENTITY)

      Asobi::Clock.room_box(room, m) { motion.room_reach(room_range) }
    end

    # Which room of its motion it takes (Motion#room): the way out for a
    # value, else the whole loop. Internal.
    def room_range = turn == "value" ? :peak : nil
  end

  class Reaction
    # How many frames a value part has: for the values 0.0, 1/60 ... 1.0.
    VALUES = 61
  end

  Reaction.prepend(Memo::Boxes)

  class Reaction
    # The picking words go through the reaction (D1) to its motion, and
    # the same reaction goes on what is picked (all its fields, sounding
    # too): ring.pulse.when_clicked.take(3) is ring.pulse.take(3).when_clicked,
    # three stars that pulse when clicked, not the whole ring as one
    # picture (0.3). One picture that is not there at 0 seconds is nil, as
    # in Motion#[] (see Motion, "picking, while it moves").
    def [](*where) = reacting_on(motion[*where])
    alias_method :slice, :[]

    def first(*count) = reacting_on(motion.first(*count))
    def last(*count) = reacting_on(motion.last(*count))
    def take(count) = reacting_on(motion.take(count))
    def drop(count) = reacting_on(motion.drop(count))

    # Without a block, an Enumerator whose answer is still the reaction:
    #   ring.pulse.when_clicked.select.with_index { |_, i| i.even? }
    def select(&block) = block ? reacting_on(motion.select(&block)) : enum_for(:select)
    def filter(&block) = block ? reacting_on(motion.filter(&block)) : enum_for(:filter)
    def reject(&block) = block ? reacting_on(motion.reject(&block)) : enum_for(:reject)

    private

    # The same reaction on the motion +picked+ (nil stays nil): a Reaction
    # again, as nothing of it plays on the page clock (Motion.react).
    def reacting_on(picked) = picked && Motion.react(picked, **to_h.except(:motion))
  end

  # Collecting the reacting parts while a reel's frames are written.
  #
  # Inside Parts.during, the SVG writer does not draw a reacting part:
  # it asks Parts.id_for(part) and writes a marker <!--asobi:p1--> where
  # the part goes. Reel then builds each part's own frames (which may hold
  # markers of further parts) until no new part turns up.
  #
  # Equal parts (==) share one id, so dot.pulse.when_clicked.repeat(12)
  # is one part with twelve markers. Ids are p1, p2 ... in the order the
  # parts first appear.
  #
  # Outside Parts.during (a plain .svg document, a preview) id_for answers
  # nil, and the writer draws the part's rest picture in its place.
  #
  # Like Asobi::Memo, the collection is kept per thread, and a build done
  # in pieces (Reel.steps) hands its own collection in for every piece.
  module Parts
    SLOT = :asobi_parts # the Thread.current slot

    # The parts found so far, in order, with their ids.
    class Collection
      attr_reader :list

      def initialize
        @ids = {}
        @list = []
      end

      def id_for(part)
        @ids.fetch(part) do
          @list << part
          @ids[part] = "p#{@list.size}"
        end
      end

      def size = @list.size
    end

    module_function

    # Run the block collecting into +collection+, and stop afterwards.
    def during(collection)
      saved = Thread.current[SLOT]
      Thread.current[SLOT] = collection
      begin
        yield
      ensure
        Thread.current[SLOT] = saved
      end
    end

    # The id of +part+ while parts are collected, else nil.
    def id_for(part) = Thread.current[SLOT]&.id_for(part)

    # The marker that stands for a part in a frame.
    def marker(id) = "<!--asobi:#{id}-->"
  end

  # --- the reaction words --------------------------------------------------

  module Reactions
    BEAT_SOURCES = %w[mic music].freeze
    VALUE_SOURCES = %w[mouse_x mouse_y mic music slider osc midi].freeze
    SOUND_PARTS = %w[volume low mid high pitch].freeze

    module_function

    # The toggle: of when_pressed, when_clicked and on_midi: true or false, or a
    # teaching error (as the all: of colored).
    def toggle(value)
      return value if value == true || value == false

      raise Messages.error(ArgumentError, :bad_toggle, got: Check.shown(value))
    end

    # On a word that has no toggle: (while_hovered, when_hovered, on_beat, by),
    # a toggle: teaches where it belongs, instead of Ruby's "unknown keyword".
    def no_toggle(word, toggle)
      raise Messages.error(ArgumentError, :toggle_not_here, word:) unless toggle.nil?
    end

    # A motion follows one value, not a list: bands: written after a motion,
    # or the whole Array of by(:music, bands: 32) given to it, teaches
    # :bands_on_motion.
    def no_bands(bands, from)
      listed = from.is_a?(Array) && !from.empty? && from.all?(Value)
      raise Messages.error(ArgumentError, :bands_on_motion) unless bands.nil? && !listed
    end

    # What a value reaction (a Reaction or a Plan::React) follows, as by
    # takes it, for a teaching error: :mic (0.3 named only the source),
    # :slider, :size, :osc, "/bass", or a value as it is written
    # (on_beat(:music), on_osc("/kick")).
    def followed(reaction)
      return Value.new(source: "band", args: [reaction.from, reaction.band, reaction.bands]).code if reaction.band
      return ":#{reaction.from}" if reaction.from
      return ":slider, #{reaction.slider.to_sym.inspect}" if reaction.slider
      return Value.new(source: "beat", args: [reaction.beat]).code if reaction.beat
      return Value.new(source: "osc_hit", args: [reaction.osc]).code if reaction.osc && reaction.hit
      return Value.new(source: "osc", args: [reaction.osc, *[reaction.lo, reaction.hi].compact]).code[3..-2] if reaction.osc
      return ":midi, #{Midi.written(reaction.midi)}" if reaction.midi && !reaction.hit
      return Value.new(source: reaction.toggle ? "midi_toggle" : "midi_hit", args: [reaction.midi]).code if reaction.midi

      Value.new(source: reaction.toggle ? "toggle" : "key", args: [reaction.key]).code
    end

    # A key as KeyboardEvent.key names it: one character ("a", "1", " ")
    # or a name ("Enter", "ArrowUp"). :space is the space bar.
    def key(key)
      return nil if key.nil?

      name = key.is_a?(Symbol) ? key.to_s : key
      ok = name.is_a?(String) && (name.size == 1 || name.match?(/\A[A-Za-z][A-Za-z0-9]+\z/))
      raise Messages.error(ArgumentError, :bad_key, got: Check.shown(key)) unless ok

      name.downcase == "space" ? " " : name.dup.freeze # (yours may change)
    end

    def beat_source(from)
      name = from.to_s if from.is_a?(Symbol) || from.is_a?(String)
      return name.dup.freeze if BEAT_SOURCES.include?(name)

      raise Messages.error(ArgumentError, :bad_beat_source, got: Check.shown(from), sources: list(BEAT_SOURCES))
    end

    def value_source(from)
      name = from.to_s if from.is_a?(Symbol) || from.is_a?(String)
      return name if VALUE_SOURCES.include?(name)
      raise Messages.error(ArgumentError, :by_mouse, got: from.inspect) if name.to_s.start_with?("mouse", "pointer")

      raise Messages.error(ArgumentError, :bad_value_source, got: Check.shown(from), sources: list(VALUE_SOURCES))
    end

    # What of the sound to follow; nil for the overall loudness.
    def sound_part(from, what)
      return nil if what.nil?
      raise Messages.error(ArgumentError, :by_mouse_what, from: ":#{from}", got: Check.shown(what)) if from.start_with?("mouse")

      name = what.to_s if what.is_a?(Symbol) || what.is_a?(String)
      unless SOUND_PARTS.include?(name)
        raise Messages.error(ArgumentError, :bad_sound_part, from: ":#{from}", got: Check.shown(what), parts: list(SOUND_PARTS))
      end

      name == "volume" ? nil : name
    end

    def list(names) = names.map { ":#{_1}" }.join(", ")
  end

  # A reaction word moves only the nearest motion word (D1): the one
  # written just before it, going through picture words (colored, rotate,
  # glowing ...), trail and one_by_one; on pictures put together, the
  # nearest word of each moving part (D12). Words written before it keep
  # playing on the page clock:
  #
  #   flower.pulse.when_clicked        a Reaction: a still picture, as 0.3
  #   flower.spin.pulse.when_clicked   a Motion: it spins all the time and
  #                                    pulses when clicked
  #
  # The answer is a Reaction when nothing is left on the page clock, and a
  # Motion otherwise (see Motion.react). Such a Motion is at rest where it
  # reacts: at(t) is the picture t seconds in with the reacting words at
  # the start of their loops.
  class Motion
    # A click (or tap) on it plays the motion once, then it rests. With
    # toggle: true each click switches it on or off: on, it plays round and
    # round; off, it ends the loop it is in, then rests (D6). Each copy of
    # it switches on its own.
    #   flower.pulse.when_clicked, flower.spin.when_clicked(toggle: true)
    def when_clicked(toggle: false) = Motion.react(self, turn: "click", toggle: Reactions.toggle(toggle) || nil)

    # It plays round and round while the pointer is over it.
    #   flower.spin.while_hovered
    def while_hovered(toggle: nil)
      Reactions.no_toggle(:while_hovered, toggle)
      Motion.react(self, turn: "hover")
    end

    # The pointer (or a finger) coming over it plays the motion once, to its
    # end even when the pointer has gone; coming over it again starts it
    # again, as a click does (0.5.0). Pictures side by side play one after
    # the other as the pointer runs across them, like the strings of a harp.
    #   flower.pulse.when_hovered
    def when_hovered(toggle: nil)
      Reactions.no_toggle(:when_hovered, toggle)
      Motion.react(self, turn: "hover", once: true)
    end

    # A key plays the motion once: one key, or (without one) any key. With
    # toggle: true each press of its key switches it on or off, as
    # when_clicked(toggle: true) does; a switch needs its key.
    #   flower.spin.when_pressed("a"), flower.pulse.when_pressed
    #   flower.spin.when_pressed("1", toggle: true)
    def when_pressed(key = nil, toggle: false)
      switch = Reactions.toggle(toggle)
      raise Messages.error(ArgumentError, :value_needs_key) if switch && key.nil?

      Motion.react(self, turn: "key", key: Reactions.key(key), toggle: switch || nil)
    end

    # Each beat heard plays the motion once. :mic is the microphone;
    # :music is the sound asobi itself plays.
    #   flower.pulse.on_beat
    def on_beat(from = :mic, toggle: nil)
      Reactions.no_toggle(:on_beat, toggle)
      Motion.react(self, turn: "beat", from: Reactions.beat_source(from))
    end

    # Each OSC message to +address+ (with a number or without) plays the
    # motion once, as a beat does (0.4.1, DESIGN.md section 17). The live
    # view takes OSC in: asobi sketch.rb.
    #   ring.flash.on_osc("/kick"), dot.pulse.on_osc("/kick").sounding(:kick)
    def on_osc(address = nil, toggle: nil)
      Reactions.no_toggle(:on_osc, toggle)
      Motion.react(self, turn: "osc", osc: Value.osc_address(address, :on_osc))
    end

    # Each hit of a pad or key of a MIDI controller plays the motion once:
    # one (note:), or (without it) any; cc: is for a button that sends a CC.
    # With toggle: true each hit switches it on or off, as when_pressed does
    # (0.6.0, DESIGN.md section 19). The browser listens (Web MIDI).
    #   ring.flash.on_midi(note: 36), dot.pulse.on_midi, flower.spin.on_midi(cc: 41, toggle: true)
    def on_midi(what = nil, cc: nil, note: nil, channel: nil, toggle: false)
      hit = Value.midi_hit(what, toggle, { cc:, note:, channel: }.compact)
      Motion.react(self, turn: "midi", **hit.reaction, hit: nil)
    end

    # A value from 0 to 1 picks the frame:
    #   flower.spin.by(:mouse_x)          the pointer, left to right
    #   flower.spin.by(:mouse_y)          the pointer, top to bottom
    #   flower.pulse.by(:mic)             how loud the microphone is
    #   flower.pulse.by(:mic, :low)       the low sounds (also :mid, :high)
    #   flower.spin.by(:mic, :pitch)      how high the sound is
    #   flower.pulse.by(:music)           the sound asobi itself plays
    #   flower.spin.by(:slider, :angle)   a slider named angle (start: 0.5 starts it half way)
    #   flower.pulse.by(:osc, "/bass")    the first number OSC sends to /bass (0 to 1)
    #   flower.pulse.by(:osc, "/note", in: 0..127)   ... from 0..127
    #   flower.pulse.by(:midi, cc: 21)    a knob of a MIDI controller (note: 36, how hard a pad is held)
    # or a value (Asobi::Value), which can move many pictures:
    #   knob = by(:slider, :size)         flower.pulse(to: 3).by(knob)
    #   dot.pulse(to: 2).by(on_beat)      dust.fade(from: 0, to: 1).by(when_pressed("1", toggle: true))
    # or a sum with one, kept from 0 to 1:
    #   flower.pulse.by(by(:mic) * 2)     flower.spin.by(1 - by(:mouse_x))
    # (bands: makes a list of values, not one: give each picture its band,
    # by(:music, bands: 32).map { |band| bar.by(band) }.)
    def by(from, what = nil, toggle: nil, bands: nil, start: nil, in: nil, cc: nil, note: nil, channel: nil)
      Reactions.no_toggle(:by, toggle)
      Reactions.no_bands(bands, from)
      raise Messages.error(ArgumentError, :flash_on_by) if flashes

      value = Value.of(from, what, binding.local_variable_get(:in), start, { cc:, note:, channel: }.compact)
      Motion.react(self, turn: "value", **value.reaction, curve: value.curve)
    end

    # Right after a reaction word that leaves parts on the page clock
    # (flower.spin.pulse.when_clicked.sounding(:pop)), the same sound as
    # Reaction#sounding. Anywhere else it teaches where to write it.
    def sounding(sound = nil)
      return super unless plan.is_a?(Plan::React)
      raise Messages.error(ArgumentError, :sounding_on_by, from: Reactions.followed(plan)) if plan.turn == "value"

      reacting(sound: Sounds.of(sound))
    end

    private

    # This reaction (its plan a Plan::React) with +changes+ to its fields.
    def reacting(**changes)
      react = Plan::React.new(**plan.to_h, **changes)
      Motion.build(every, plan: react, seed:) { |t| react.source.moment(t, Motion.resting(react)) }
    end
  end

  module Art
    # The reaction words need a picture in motion. On a still picture they
    # teach where to write them; on something that becomes a motion (a list
    # holding one) they work on that motion.
    #
    # Inside a class that includes Art they are the picture's own words,
    # as spin is: a bare by there is not a value (write Asobi.by for one,
    # D15; see Reactions.motion_of).
    def when_clicked(toggle: false) = Reactions.motion_of(self, :when_clicked).when_clicked(toggle:)
    def while_hovered(toggle: nil) = Reactions.motion_of(self, :while_hovered).while_hovered(toggle:)
    def when_hovered(toggle: nil) = Reactions.motion_of(self, :when_hovered).when_hovered(toggle:)
    def when_pressed(key = nil, toggle: false) = Reactions.motion_of(self, :when_pressed).when_pressed(key, toggle:)
    def on_beat(from = :mic, toggle: nil) = Reactions.motion_of(self, :on_beat).on_beat(from, toggle:)
    def on_osc(address = nil, toggle: nil) = Reactions.motion_of(self, :on_osc).on_osc(address, toggle:)

    def on_midi(what = nil, cc: nil, note: nil, channel: nil, toggle: false)
      Reactions.motion_of(self, :on_midi).on_midi(what, cc:, note:, channel:, toggle:)
    end

    def by(from, what = nil, toggle: nil, bands: nil, start: nil, in: nil, cc: nil, note: nil, channel: nil)
      range = binding.local_variable_get(:in)
      example = Reactions::IN_CLASS.fetch({ "osc" => :by_osc, "midi" => :by_midi }.fetch(from.is_a?(Symbol) ? from.name : from, :by))
      Reactions.motion_of(self, :by, example:).by(from, what, toggle:, bands:, start:, in: range, cc:, note:, channel:)
    end

    # sounding belongs right after a reaction word (Reaction#sounding). On
    # any other picture, or on a motion, it teaches where to write it.
    def sounding(_sound = nil) = raise(Messages.error(ArgumentError, :sounding_needs_reaction))
  end

  module Reactions
    # The reaction word of each turn (a hover that plays once: see word).
    WORDS = { "click" => :when_clicked, "hover" => :while_hovered, "key" => :when_pressed,
              "beat" => :on_beat, "osc" => :on_osc, "midi" => :on_midi, "value" => :by }.freeze

    # The word of a reaction with these fields.
    def self.word(turn, once) = once ? :when_hovered : WORDS.fetch(turn)

    EXAMPLES = {
      when_clicked: "flower.pulse.when_clicked", while_hovered: "flower.spin.while_hovered",
      when_hovered: "flower.pulse.when_hovered",
      when_pressed: "flower.spin.when_pressed(\"a\")", on_beat: "flower.pulse.on_beat",
      on_osc: "flower.pulse.on_osc(\"/kick\")", on_midi: "flower.pulse.on_midi(note: 36)", by: "flower.spin.by(:mouse_x)"
    }.freeze

    # How to write each word inside a class that includes Asobi::Art (D15):
    # a value with Asobi. in front, a reaction right after a motion word.
    # by_osc and by_midi are by's, when it was by(:osc, ...) or by(:midi, ...).
    IN_CLASS = {
      by: "circle(20).pulse(to: 2).by(Asobi.by(:slider, :size))",
      by_osc: "circle(20).pulse(to: 2).by(Asobi.by(:osc, \"/bass\"))",
      by_midi: "circle(20).pulse(to: 2).by(Asobi.by(:midi, cc: 21))",
      on_beat: "circle(20).pulse(to: 2).by(Asobi.on_beat)",
      on_osc: "circle(20).pulse(to: 2).by(Asobi.on_osc(\"/kick\"))",
      on_midi: "circle(20).pulse(to: 2).by(Asobi.on_midi(note: 36))",
      when_pressed: "circle(20).pulse(to: 2).by(Asobi.when_pressed(\"1\"))",
      when_clicked: "circle(20).pulse.when_clicked", while_hovered: "circle(20).spin.while_hovered",
      when_hovered: "circle(20).pulse.when_hovered"
    }.freeze

    # The motion +thing+ is, or a teaching error naming +word+ (and showing
    # +example+, how to write it inside a class).
    #
    # Inside a class that includes Asobi::Art a bare by (on_beat,
    # when_pressed, on_osc, on_midi, when_clicked, while_hovered, when_hovered)
    # is the picture's own reaction word. To find the picture's motion its
    # to_art runs, and meets the same word on the same picture, which is
    # still becoming a picture (Cycle.inside?): that is the teaching error
    # :value_in_class, which shows Asobi.by (D15).
    def self.motion_of(thing, word, example: IN_CLASS.fetch(word))
      raise Messages.error(ArgumentError, :value_in_class, word:, example:) if Cycle.inside?(thing)

      found = Motion.reach(thing)
      return found if found.is_a?(Motion)

      raise Messages.error(ArgumentError, :reaction_needs_motion, word:, example: EXAMPLES.fetch(word))
    end

    # The error for +react+ (a Plan::React) in a picture that can only be a
    # row of frames, where it would never play.
    def self.lost(react)
      word = word(react.turn, react.once)
      Messages.error(ArgumentError, :reaction_lost, word:, example: EXAMPLES.fetch(word)[/\.\K#{word}.*/])
    end
  end

  Messages.add(:flash_on_by,
               en: "flash jumps bright the moment it starts, so it cannot follow a value with by. " \
                   "To fade in as the value grows, use fade, like:  circle.fade(from: 0, to: 1).by(:mic)",
               ja: "flash は始まった瞬間にパッと光る動きなので、by で値に合わせることはできません。" \
                   "値が大きいほど現れるようにするなら fade を使ってください。例：circle.fade(from: 0, to: 1).by(:mic)")
  Messages.add(:reaction_needs_motion,
               en: "%{word} turns the pages of a motion, so write it right after a motion word (pulse, spin, sway ...), like %{example}",
               ja: "%{word} は動きのコマをめくる言葉です。動きの言葉（pulse、spin、sway など）のすぐ後ろに書いてください。例：%{example}")
  Messages.add(:reaction_lost,
               en: "%{word} would never play here: a word after it (like one_by_one, in_row or animate) takes the moving picture apart, " \
                   "so all of it becomes one row of frames. Write that word before the motion that %{word} plays, " \
                   "like stars.bounce.one_by_one.spin.pulse.%{example}",
               ja: "ここでは %{word} が動きません。後ろの言葉（one_by_one、in_row、animate など）が動いている絵を分けるので、" \
                   "全体がひと続きのコマになります。その言葉を、%{word} で動かす動きより前に書いてください。" \
                   "例：stars.bounce.one_by_one.spin.pulse.%{example}")
  Messages.add(:bad_key,
               en: "when_pressed needs one key, as a letter or a key name, like when_pressed(\"a\") or when_pressed(\"ArrowUp\"). Leave it out for any key. You gave %{got}.",
               ja: "when_pressed にはキーを1つ、文字かキーの名前で渡してください（いまは %{got}）。どのキーでもよければ省きます。例：when_pressed(\"a\")、when_pressed(\"ArrowUp\")")
  Messages.add(:bad_beat_source,
               en: "on_beat can listen to %{sources}, like flower.pulse.on_beat(:mic). You gave %{got}.",
               ja: "on_beat が聞けるのは %{sources} です（いまは %{got}）。例：flower.pulse.on_beat(:mic)")
  Messages.add(:bad_value_source,
               en: "by can follow %{sources}, like flower.spin.by(:mouse_x) or flower.pulse.by(:mic). You gave %{got}.",
               ja: "by が追えるのは %{sources} です（いまは %{got}）。例：flower.spin.by(:mouse_x)、flower.pulse.by(:mic)")
  Messages.add(:by_mouse,
               en: "by follows the pointer one way at a time: :mouse_x (left to right) or :mouse_y (top to bottom), like flower.spin.by(:mouse_x). You gave %{got}.",
               ja: "マウスは向きを1つ選んでください。:mouse_x（左から右）か :mouse_y（上から下）です（いまは %{got}）。例：flower.spin.by(:mouse_x)")
  Messages.add(:by_mouse_what,
               en: "by(%{from}) follows the pointer and takes nothing more, so leave out %{got}, like flower.spin.by(%{from}). The second word is for sound, like flower.pulse.by(:mic, :low)",
               ja: "by(%{from}) はマウスを追うので、%{got} は要りません。例：flower.spin.by(%{from})。2つ目の言葉は音のためのものです。例：flower.pulse.by(:mic, :low)")
  Messages.add(:bad_sound_part,
               en: "by(%{from}, ...) can follow %{parts}, like flower.pulse.by(%{from}, :low). You gave %{got}.",
               ja: "by(%{from}, ...) で追えるのは %{parts} です（いまは %{got}）。例：flower.pulse.by(%{from}, :low)")
end
