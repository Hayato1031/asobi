# frozen_string_literal: true

module Asobi
  # The tempo of a sketch, in beats per minute, so that motions can follow
  # a song without working out seconds by hand:
  #
  #   bpm 128
  #   show flower.spin(beats: 8).pulse(every: beats(1))
  #
  # bpm and beats are words (see Asobi::Shapes); this module keeps the
  # tempo they share. It is 120 until a sketch says otherwise (two beats a
  # second), and every run of a sketch starts at 120 again (Sketch.run and
  # Sketch.forget call reset!), so one sketch's tempo never reaches the next.
  #
  # From 0.6.0 on the beats can also come from outside while the picture
  # plays (DESIGN.md section 19): bpm takes what happens on each beat, and
  # everything written in beats follows it in the browser.
  #
  #   bpm on_osc("/beat")                 one message, one beat (its number: which beat)
  #   bpm on_midi(:clock)                 the clock of a DAW or a drum machine
  #   bpm when_pressed("t")               tapped by hand
  #   bpm on_osc("/beat"), start: 128     the tempo until a beat comes (else 120)
  #
  # Ruby works at the start: tempo then: at(t), the frames and every number
  # are those of 128 beats a minute, and only the browser's clock changes.
  #
  # Words turn beats into seconds when they are called. A block that runs
  # later, while frames are made (animate { ... beats(1) ... }), reads the
  # tempo then: Sketch.finish and finish_some put the sketch's own tempo
  # back for that time (during).
  module Tempo
    DEFAULT = 120.0 # beats per minute, before a sketch sets one

    # What can say the beats from outside: the source of its value (Value)
    # => its field in the reel's "tempo". Its name there is the value's
    # first argument ("/beat", "clock", "t").
    SIGNALS = { "osc_hit" => "osc", "midi_clock" => "midi", "key" => "key" }.freeze

    # A tempo: beats per minute, and what says the beats from outside,
    # [field, name] (["osc", "/beat"]), or nil.
    Setting = Data.define(:bpm, :signal)
    START = Setting.new(DEFAULT, nil)

    @now = START

    class << self
      # The Setting now: what Sketch keeps for the frames made later.
      attr_reader :now

      # The tempo now, in beats per minute (a Float).
      def bpm = @now.bpm

      # What says the beats from outside, [field, name], or nil.
      def signal = @now.signal

      # Make +value+ the tempo, and answer it as a Float: a number above 0,
      # or what happens on each beat (SIGNALS) with the tempo to +start+ at.
      def set(value, start = nil)
        return follow(value, start) if value.is_a?(Value)

        unless start.nil?
          got = "bpm #{[*(Check.shown(value) unless value.nil?), "start: #{Check.shown(start)}"].join(", ")}"
          raise Messages.error(ArgumentError, :start_needs_hits, got:)
        end
        # (bpm "/beat", bpm :clock: what brings the beats, without its word)
        raise Messages.error(ArgumentError, :bpm_needs_hits, got: "bpm #{value.inspect}") if %i[clock midi osc].include?(value) || (value.is_a?(String) && value.start_with?("/"))

        tempo = Check.number(value, word: :bpm, name: :tempo, example: "bpm 128", of: :time)
        raise Messages.error(ArgumentError, :bad_bpm, got: value.inspect) unless tempo.positive? && tempo.finite?

        change(tempo, nil)
      end

      # Back to 120, as at the start of every run of a sketch.
      def reset!
        @now = START
        bpm
      end

      # Run the block at +setting+, then put the tempo back as it was (also
      # when the block fails or is stopped).
      def during(setting)
        saved = @now
        @now = setting
        yield
      ensure
        @now = saved
      end

      # +count+ beats at the tempo now (Beats). +count+ must be a number
      # above 0; +word+, +name+ and +example+ say where it was given, for
      # the teaching error.
      def beats(count, word: :beats, name: :count, example: "beats(4)")
        Check.number(count, word:, name:, example:, of: :time)
        found = Beats.new(Beats.plain(count), bpm)
        return found if count.positive? && found.to_f.positive? # (1r / 10**400 is 0 as a Float)

        raise Messages.error(ArgumentError, :need_beats, word:, name:, example:, got: count.inspect)
      end

      private

      # The beats come from +value+: only what happens at a moment says one.
      def follow(value, start)
        if value.source == "beat"
          raise Messages.error(ArgumentError, :bpm_not_on_beat, got: "bpm #{value.code}")
        end

        field = SIGNALS[value.source] unless value.sum
        raise Messages.error(ArgumentError, :bpm_needs_hits, got: "bpm #{value.code}") unless field

        unless start.nil? || (Check.number?(start) && start.to_f.positive? && start.to_f.finite?)
          raise Messages.error(ArgumentError, :bad_bpm_start, got: Check.shown(start))
        end

        change(start.nil? ? DEFAULT : start.to_f, [field, value.args.first].freeze)
      end

      def change(bpm, signal)
        @now = Setting.new(bpm, signal)
        bpm
      end
    end
  end

  # A length in beats: what beats(4) answers. It is its seconds at the tempo
  # it was written at, and counts, compares and prints as that Float does,
  # but it knows its beats: a motion that gets one for its loop is a motion
  # in beats (spin(every: beats(8)) is spin(beats: 8)), which follows beats
  # from outside (DESIGN.md section 19).
  #
  #   beats(4) * 2, beats(4) / 2, beats(1) + beats(2)   still beats
  #   beats(4) / beats(1)                               4.0, how many times
  #   beats(1) + 0.5                                    seconds, a Float
  class Beats < Numeric
    # Everything else is asked of the seconds (+to_f+), with other Beats as
    # their seconds: all that Ruby's own numbers can do. (Written out, as a
    # block would not go into another Ractor with them.)
    module Seconds
      ((Float.instance_methods(false) | Numeric.instance_methods(false)) - %i[to_f inspect dup clone singleton_method_added])
        .each do |word|
          module_eval <<~RUBY, __FILE__, __LINE__ + 1
            def #{word}(*given, **ways, &block)
              to_f.public_send(:#{word}, *given.map { Beats.plain(_1) }, **ways.transform_values { Beats.plain(_1) }, &block)
            end
          RUBY
        end
    end
    include Seconds

    FINEST = 10**9 # the largest denominator of a count that is kept as a fraction
    RANDOM = %w[rand random_number].freeze # what picks a number of a Range

    # +thing+, but Beats as their seconds.
    def self.plain(thing) = thing.is_a?(Beats) ? thing.to_f : thing

    # +number+ as beats are counted: a fraction where it is one (0.1 is 1/10,
    # 1 / 3.0 is 1/3), else a Float. So nothing is lost by counting: ten times
    # 0.1 is 1, and beats(3) - beats(2) - beats(1) is nothing at all.
    def self.counted(number)
      return number if number.is_a?(Integer) || (number.is_a?(Rational) && number.denominator <= FINEST)

      number = number.to_f
      return number unless number.finite?

      near = number.rationalize
      near.denominator <= FINEST && near.to_f == number ? near : number
    end

    # How many times +other+ goes into +seconds+ (both Floats): a whole number
    # where only their rounding is between, so that 4 beats are 16 quarters of
    # one at every tempo, also in a (0..beats(4)).step(beats(0.25)).
    def self.times(seconds, other)
      found = seconds / other
      return found unless found.finite?

      near = found.round
      (found - near).abs <= found.abs * 4 * Float::EPSILON ? near.to_f : found
    end

    # How many beats, and at how many a minute they were written.
    attr_reader :count, :bpm

    # The seconds (+seconds+: worked out already, as Floats are).
    attr_reader :to_f

    def initialize(count, bpm, seconds = nil)
      super()
      @count = Beats.counted(count)
      @bpm = bpm
      @to_f = (seconds || (@count * 60.0 / bpm)).to_f
      freeze
    end

    def *(other) = scales?(other) ? changed(count * Beats.counted(other)) : to_f * Beats.plain(other)

    def /(other)
      return Beats.times(to_f, other.to_f) if other.is_a?(Beats)
      return to_f / other unless scales?(other)

      by = Beats.counted(other)
      changed(by.zero? ? count.to_f / other : count.quo(by))
    end
    alias fdiv /
    alias quo /

    def div(other) = other.is_a?(Beats) && !other.zero? ? (self / other).floor : to_f.div(Beats.plain(other))

    def +(other) = other.is_a?(Beats) ? changed(count + other.at(bpm)) : to_f + other

    # From one to another. (rand(beats(1)..beats(4)) asks this too, and picks
    # whole numbers only for all but a Float.)
    def -(other)
      return to_f - Beats.plain(other) if !other.is_a?(Beats) || RANDOM.include?(caller_locations(1, 1).first&.base_label)

      changed(count - other.at(bpm))
    end

    def -@ = changed(-count)
    def +@ = self
    def abs = to_f.negative? ? -self : self
    alias magnitude abs

    # 2 * beats(1) is 2 beats too: Ruby asks the beats to make 2 into
    # something it can multiply by.
    def coerce(other) = [Left.new(other), self]

    # The same seconds are the same number, also as the key of a Hash (among
    # beats: a Float there never asks whether something else is its equal).
    def eql?(other) = to_f.eql?(Beats.plain(other))
    def hash = to_f.hash

    # list[beats(2)], "ab" * beats(1): as the seconds, where Ruby wants a whole
    # number.
    def to_int = to_f.to_int

    # How many beats of a tempo of +tempo+ a minute it lasts.
    def at(tempo) = bpm == tempo ? count : Beats.counted(to_f * tempo / 60)

    # (beats(4) / 0 is Infinity, as the seconds are.)
    def inspect = count.finite? ? "beats(#{Asobi.fmt(count)})" : to_f.inspect
    def to_json(...) = to_f.to_json(...)

    private

    def scales?(other) = other.is_a?(Numeric) && !other.is_a?(Beats) && other.real?
    def changed(count) = Beats.new(count, bpm)

    # The number on the left of beats (2 * beats(1), 0.5 + beats(1)).
    class Left < Numeric
      include Seconds

      def initialize(number)
        super()
        @number = number
        freeze
      end

      def to_f = @number.to_f
      def *(other) = other * @number
      def /(other) = Beats.times(to_f, other.to_f)
      def div(other) = other.zero? ? to_f.div(other.to_f) : (self / other).floor
      # (0 + beats(1): how [beats(1), beats(2)].sum begins)
      def +(other) = 0.equal?(@number) ? other : to_f + other.to_f
      def inspect = @number.inspect
    end
    private_constant :Left
  end

  Messages.add(:bad_bpm,
               en: "bpm needs a tempo above 0, in beats per minute, like bpm 128. You gave %{got}.",
               ja: "bpm には 0 より大きいテンポ（1分あたりの拍の数）を渡してください（いまは %{got}）。例：bpm 128")
  Messages.add(:bad_bpm_start,
               en: "start: needs a tempo above 0, in beats per minute, like bpm on_osc(\"/beat\"), start: 128. You gave %{got}.",
               ja: "start: には 0 より大きいテンポ（1分あたりの拍の数）を渡してください（いまは %{got}）。" \
                   "例：bpm on_osc(\"/beat\"), start: 128")
  Messages.add(:bpm_needs_hits,
               en: "bpm can follow something that happens once on every beat: an OSC message, a MIDI clock, or a key you tap. " \
                   "Use one of these, like bpm on_osc(\"/beat\"), bpm on_midi(:clock) or bpm when_pressed(\"t\"). You gave %{got}.",
               ja: "bpm が合わせられるのは、1拍ごとに1回起きるものです：OSC のメッセージ、MIDI の時計、手で叩くキー（いまは %{got}）。" \
                   "例：bpm on_osc(\"/beat\")、bpm on_midi(:clock)、bpm when_pressed(\"t\")")
  Messages.add(:bpm_not_on_beat,
               en: "bpm can't follow on_beat: it hears the kicks of a song, and a kick is not always a beat. " \
                   "Use something that comes on every beat, like bpm on_osc(\"/beat\"), bpm on_midi(:clock) or " \
                   "bpm when_pressed(\"t\"). You gave %{got}.",
               ja: "bpm は on_beat には合わせられません。on_beat が聞くのは曲のキックで、キックは拍とは限らないからです（いまは %{got}）。" \
                   "拍ごとに必ず来るものを使ってください。例：bpm on_osc(\"/beat\")、bpm on_midi(:clock)、bpm when_pressed(\"t\")")
  Messages.add(:start_needs_hits,
               en: "start: is the tempo until the first beat comes from outside, so it goes with what brings the beats, " \
                   "like bpm on_osc(\"/beat\"), start: 128. For a tempo that stays, write bpm 128. You gave %{got}.",
               ja: "start: は、外から最初の拍が来るまでのテンポなので、拍を運ぶものと一緒に書きます（いまは %{got}）。" \
                   "例：bpm on_osc(\"/beat\"), start: 128。ずっと同じテンポなら bpm 128 と書いてください")
  Messages.add(:need_beats,
               en: "%{word} needs %{name} to be more than 0 beats, like %{example}. You gave %{got}.",
               ja: "%{word} の %{name} には 0 より大きい拍の数を渡してください（いまは %{got}）。例：%{example}")
  Messages.add(:every_and_beats,
               en: "%{word} takes its loop in seconds (every:, or the first number) or in beats (beats:), not both, " \
                   "like %{example}. You gave %{every} seconds and %{beats} beats.",
               ja: "%{word} の長さは、秒（every: か最初の数）か拍（beats:）のどちらか一方で書いてください" \
                   "（いまは %{every} 秒と %{beats} 拍）。例：%{example}")
end
