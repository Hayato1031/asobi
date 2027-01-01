# frozen_string_literal: true

module Asobi
  # What a MIDI controller sends, as a picture names it (0.6.0, DESIGN.md
  # section 19): one String, the same in Ruby, in the reel and in the browser.
  #
  #   "cc:21"     a knob or a fader, or a button that sends a CC
  #   "note:36"   a pad or a key
  #   "note:*"    any pad or key (on_midi alone)
  #   "pitch"     how high the last key pressed is
  #   "cc:21@2"   the same, on channel 2 alone (without @: on every channel)
  #
  # by(:midi, ...) and on_midi (Asobi::Value) make the names here, with their
  # teaching errors. Ruby never hears a message: the browser listens (player.js).
  module Midi
    # What each number is, for the examples: a knob, a pad.
    USUAL = { cc: 21, note: 36 }.freeze
    # How a name is made: what it is, its number, its channel.
    NAME = /\A(cc|note|pitch)(?::(\d+|\*))?(?:@(\d+))?\z/

    module_function

    # The name of what by(:midi, +what+, cc:, note:, channel:) follows
    # (+given+: the keywords written, without those that are nil).
    def followed(what, given)
      one!(:by, what, given)
      pitch = [:pitch, "pitch"].include?(what)
      raise needs_what(:by, what, given) unless pitch || (what.nil? && kind(given))

      named(:by, what, given, pitch ? "pitch" : nil)
    end

    # The name of what on_midi(+what+, cc:, note:, channel:) waits for, or
    # "clock" for on_midi(:clock).
    def hit(what, given)
      one!(:on_midi, what, given)
      return "clock" if clock?(what)
      raise needs_what(:on_midi, what, given) unless what.nil?

      named(:on_midi, nil, given, kind(given) ? nil : "note:*")
    end

    def clock?(what) = [:clock, "clock"].include?(what)

    # cc:, note: or channel: (+given+) on a by of something else. +got+: that
    # by as it was written.
    def none!(given, got)
      raise Messages.error(ArgumentError, :midi_only, got:) unless given.empty?
    end

    # on_midi(:clock) anywhere but after bpm.
    def clock_elsewhere = Messages.error(ArgumentError, :midi_clock_is_for_bpm)

    # +name+ as it is written: what is between the parentheses of by(:midi,
    # ...) and on_midi(...), "cc: 21, channel: 2" ("" for any key).
    def written(name)
      kind, number, channel = NAME.match(name)&.captures
      return ":clock" unless kind

      [(kind == "pitch" ? ":pitch" : ("#{kind}: #{number}" unless number == "*")), ("channel: #{channel}" if channel)].compact.join(", ")
    end

    # --- what is wrong with it -----------------------------------------------

    # Two of cc:, note: and +what+; a clock goes with nothing at all.
    def one!(word, what, given)
      return unless (given.key?(:cc) && given.key?(:note)) || (what && kind(given)) || (clock?(what) && !given.empty?)

      kept = clock?(what) ? {} : given.slice(kind(given))
      kept = kept.transform_values { _1 if number?(_1, 0..127) }
      raise Messages.error(ArgumentError, :midi_one_thing, word: called(word), got: code(word, what, given),
                                                           example: example(word, (what if clock?(what)), kept))
    end

    # The name itself, its number and its channel checked (+fixed+: one
    # without a number).
    def named(word, what, given, fixed)
      kind = kind(given)
      unless fixed || number?(given[kind], 0..127)
        raise Messages.error(ArgumentError, :bad_midi_number, name: kind, got: Check.shown(given[kind]),
                                                              example: example(word, nil, { kind => meant(given[kind]) }))
      end
      name = fixed || "#{kind}:#{given[kind]}"
      return name unless given.key?(:channel)
      return "#{name}@#{given[:channel]}" if number?(given[:channel], 1..16)

      raise Messages.error(ArgumentError, :bad_midi_channel, got: Check.shown(given[:channel]), example: code(word, what, { **given, channel: 2 }))
    end

    # Which of the two is written, :cc or :note (nil: none).
    def kind(given) = USUAL.keys.find { given.key?(_1) }

    # by(:midi, 21) means one of cc: 21 and note: 21: the example shows it.
    def needs_what(word, what, given)
      number = what if number?(what, 0..127)
      Messages.error(ArgumentError, :midi_needs_what, word: called(word), got: code(word, what, given),
                                                      example: example(word, nil, { (word == :by ? :cc : :note) => number }))
    end

    def number?(thing, range) = thing.is_a?(Integer) && range.cover?(thing)

    # The number somebody meant who wrote a note's name (note: :c4 is 60).
    def meant(thing)
      number = Sounds.of(thing) if thing.is_a?(Symbol) || thing.is_a?(String)
      number if number?(number, 0..127)
    rescue ArgumentError
      nil
    end

    # A line that works (a number that is nil: the usual one). The clock is
    # on_midi's alone, whichever word it was given to.
    def example(word, what, given)
      return "bpm on_midi(:clock)" if clock?(what)

      code(word, what, given.to_h { |name, number| [name, number || USUAL.fetch(name)] })
    end

    def called(word) = word == :by ? "by(:midi)" : "on_midi"

    # by(:midi, ...) or on_midi(...) with what it was given.
    def code(word, what, given)
      shown = [*(Sums.shown(what) unless what.nil?), *given.map { |name, number| "#{name}: #{Sums.shown(number)}" }]
      return "by(#{[":midi", *shown].join(", ")})" if word == :by

      shown.empty? ? "on_midi" : "on_midi(#{shown.join(", ")})"
    end

    private_class_method :one!, :named, :kind, :needs_what, :number?, :meant, :example, :called, :code
  end

  Messages.add(:midi_needs_what,
               en: "%{word} needs the number of what you touch, with its name: cc: for a knob, a fader or a button, " \
                   "note: for a pad or a key, like %{example}. You gave %{got}. To find the number, show a picture with " \
                   "that example in it, press L in the browser and touch the knob or the pad: its number is there.",
               ja: "%{word} には、動かすものの番号を名前つきで書いてください。つまみ・フェーダー・ボタンは cc:、パッド・鍵盤は note: です" \
                   "（いまは %{got}）。例：%{example}。番号は、この例を使った絵を出してブラウザで L を押し、つまみやパッドに触ると分かります")
  Messages.add(:bad_midi_number,
               en: "%{name}: needs a whole number from 0 to 127, like %{example}. You gave %{got}. " \
                   "To find the number, press L in the browser and touch the knob or the pad.",
               ja: "%{name}: には 0 から 127 までの整数を渡してください（いまは %{got}）。例：%{example}。" \
                   "番号は、ブラウザで L を押してからつまみやパッドに触ると分かります")
  Messages.add(:bad_midi_channel,
               en: "channel: needs a whole number from 1 to 16, like %{example}. Leave it out to follow every channel. You gave %{got}.",
               ja: "channel: には 1 から 16 までの整数を渡してください（いまは %{got}）。例：%{example}。書かなければ、どのチャンネルにもついていきます")
  Messages.add(:midi_one_thing,
               en: "%{word} follows one thing at a time. You gave %{got}. Write one of them, like %{example}",
               ja: "%{word} がついていけるのは1つだけです（いまは %{got}）。どれか1つにしてください。例：%{example}")
  Messages.add(:midi_only,
               en: "cc:, note: and channel: say which knob or pad of a MIDI controller to follow, so they go with :midi, " \
                   "like by(:midi, cc: 21). You gave %{got}.",
               ja: "cc:・note:・channel: は、MIDI の機材のどのつまみやパッドかを書くものなので、:midi と一緒に使います（いまは %{got}）。" \
                   "例：by(:midi, cc: 21)")
  Messages.add(:midi_clock_is_for_bpm,
               en: "on_midi(:clock) is the beat of a DAW or a drum machine, so it goes after bpm: bpm on_midi(:clock). " \
                   "Then what you write in beats follows it, like flower.pulse(beats: 1).",
               ja: "on_midi(:clock) は DAW やドラムマシンの拍なので、bpm の後ろに書きます。例：bpm on_midi(:clock)。" \
                   "すると、拍で書いた動き（flower.pulse(beats: 1) など）がそれに合います")
  Messages.add(:too_many_midi,
               en: "This picture follows %{count} knobs, pads and keys over MIDI, more than the 32 asobi can follow. Use fewer, " \
                   "or give one to several motions, like knob = by(:midi, cc: 21)",
               ja: "この絵が使う MIDI のつまみ・パッド・鍵盤は %{count} 個で、32 個を超えています。減らすか、1つをいくつもの動きに" \
                   "使ってください。例：knob = by(:midi, cc: 21)")
end
