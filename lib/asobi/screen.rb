# frozen_string_literal: true

module Asobi
  # The screen effects (0.4.0, DESIGN.md section 16: 画面効果 and ④ の細部):
  # show and save("x.html") take them as options, beside on:, paper: and
  # grain:, and the browser lays them over the whole picture (screen.js).
  #
  #   show flower, crt: true
  #   show flower, crt: 0.6, chromatic: 0.3, glitch: on_beat, pixelated: by(:slider, :pixels)
  #   show flower, glitch: on_osc("/kick"), crt: by(:osc, "/crt")
  #
  # A strength is nil or false (no effect), true (the strength in STRENGTH),
  # a number from 0 to 1, or a value (Asobi::Value: a slider, a key, a
  # switch, a beat, the pointer, how loud or high a sound is, OSC, MIDI), or a sum
  # with one (glitch: low * 0.5), which is kept from 0 to 1. The reel
  # writes them in its "screen" field (Canvas.reel), in the order they are
  # laid on, whatever order they were written in.
  module Screen
    # The effects, in the order they are laid on: each works on what the one
    # before it made, so crt, the last, is the monitor.
    EFFECTS = %i[feedback pixelated glitch chromatic crt].freeze

    # What true means for each effect. One table, so the numbers can change
    # in one place.
    STRENGTH = { feedback: 0.5, pixelated: 0.4, glitch: 0.5, chromatic: 0.5, crt: 0.5 }.freeze

    module_function

    # The strengths of the effects in +options+ (the keywords of show that
    # no other word takes: crt:, chromatic: ...) that are on, as a Hash in
    # the order they were written: name => a Float, or a Value. Raises the
    # teaching error of the first strength that is wrong, and Ruby's own for
    # a keyword that is no effect.
    def read(options)
      unknown = options.keys - EFFECTS
      unless unknown.empty?
        raise ArgumentError, "unknown keyword#{"s" if unknown.size > 1}: #{unknown.map(&:inspect).join(", ")}"
      end

      options.each_with_object({}) do |(name, given), out|
        strength = strength(name, given)
        out[name] = strength unless strength.nil?
      end
    end

    # The strength of effect +name+ given as +given+: nil for none, a Float,
    # or a Value.
    def strength(name, given)
      return nil if given.nil? || given == false
      return STRENGTH.fetch(name) if given == true
      return given if Value.number?(given) && given.reaction # (on_midi(:clock) has none, and says so)

      raise Messages.error(ArgumentError, :screen_bands, name:, got: Check.shown(given)) if given.is_a?(Array)
      return given.to_f if Check.number?(given) && given >= 0 && given <= 1

      raise Messages.error(ArgumentError, :screen_strength, name:, got: Check.shown(given))
    end

    # The "screen" field of a reel for the strengths +read+ made: effect name
    # => a number from 0 to 1, or the head of the react node that value
    # makes (as .by(value) writes it: {"turn" => "value", "slider" => "size"},
    # and its curve), in the order the effects are laid on.
    def field(read)
      EFFECTS.each_with_object({}) do |name, out|
        next unless read.key?(name)

        strength = read[name]
        given = strength.is_a?(Value) && { turn: "value", **strength.reaction, curve: strength.curve }
        out[name.to_s] = given ? Canvas.react_fields(given) : strength
      end
    end

    # The "values" of a reel with the sliders, the keys of the switches, the
    # OSC addresses and the knobs and pads (MIDI) the effects use added to what
    # the picture declares (+base+, or nil): sliders in the order they were
    # made, the others after the picture's, in the order the effects were
    # written. Counted with the picture's against Canvas::MAX_SLIDERS,
    # Canvas::MAX_TOGGLES, Canvas::MAX_OSC (DESIGN.md section 17) and
    # Canvas::MAX_MIDI (section 19).
    #
    # A band of a sound (glitch: by(:music, bands: 32).first) declares the
    # bands too: how many the picture's values said (+declared+, or nil)
    # and the effects' must be one number (:bands_differ), and the reel
    # listens to as many as they say.
    #
    # The values that go with what the picture sends (+sends+: Asobi::Sendings)
    # are used as those of the effects are, and come after them; then the
    # OSC address that says the beats (+heard+: bpm on_osc("/beat")).
    def values(read, base, declared = nil, sends = [], heard = [])
      sliders = []
      toggles = []
      osc = []
      midi = []
      bands = declared
      [*read.values, *sends.flat_map(&:values)].each do |strength|
        next unless strength.is_a?(Value)

        sliders << strength.args.first if strength.source == "slider"
        toggles << strength.switch if strength.switch
        osc << strength.args.first if strength.osc?
        midi << strength.midi if strength.midi
        next unless strength.banded?

        n = strength.args.last # args: sound, band, bands
        raise Messages.error(ArgumentError, :bands_differ, a: bands, b: n) if bands && bands != n

        bands = n
      end
      osc.concat(heard)
      return base if [sliders, toggles, osc, midi].all?(&:empty?) && bands == declared

      base ||= {}
      sliders = Values.in_order((base["sliders"] || []) | sliders)
      toggles = (base["toggles"] || []) | toggles
      osc = (base["osc"] || []) | osc
      midi = (base["midi"] || []) | midi
      raise Messages.error(ArgumentError, :too_many_sliders, count: sliders.size) if sliders.size > Canvas::MAX_SLIDERS
      raise Messages.error(ArgumentError, :too_many_toggles, count: toggles.size) if toggles.size > Canvas::MAX_TOGGLES
      raise Messages.error(ArgumentError, :too_many_osc, count: osc.size) if osc.size > Canvas::MAX_OSC
      raise Messages.error(ArgumentError, :too_many_midi, count: midi.size) if midi.size > Canvas::MAX_MIDI

      out = Values.sliding(sliders)
      out["toggles"] = toggles unless toggles.empty?
      listened = [base.fetch("bands", 0), bands || 0].max
      out["bands"] = listened if listened.positive?
      out["osc"] = osc unless osc.empty?
      out["midi"] = midi unless midi.empty?
      out
    end

    # renderer: :svg, and what has no screen (a saved .svg), cannot draw
    # effects: :svg_screen when any is on (+read+ is not empty).
    def no_svg!(read)
      raise Messages.error(ArgumentError, :svg_screen) unless read.empty?
    end

    # +options+ of to_svg and save("x.svg") without the screen keywords: an
    # effect that is on is :svg_file_screen (save an .html, or leave it out),
    # and false and nil pass (SVG.document never sees them).
    def for_svg(options)
      screen = options.slice(*EFFECTS)
      return options if screen.empty?
      raise Messages.error(ArgumentError, :svg_file_screen) if screen.any? { |_, given| !given.nil? && given != false }

      options.except(*EFFECTS)
    end
  end
end
